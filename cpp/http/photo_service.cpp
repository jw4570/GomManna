#include "photo_service.hpp"

#include <openssl/rand.h>

#include <algorithm>
#include <chrono>
#include <string>
#include <utility>


namespace gommanna {
namespace {
Result<MemberView> visible_member(IRepository& repository, const Id& actor,
                                  const Id& room, const Id& member_id, TimeMs now) {
    auto result = repository.list_visible_members(actor, room, now);
    if (const auto* error = std::get_if<Error>(&result)) return *error;
    for (auto& view : std::get<std::vector<MemberView>>(result)) {
        if (view.member.id == member_id) return std::move(view);
    }
    return Error{ErrorCode::not_found, "member not found"};
}

Result<MemberView> own_member(IRepository& repository, const Id& actor,
                              const Id& room, TimeMs now) {
    auto result = repository.list_visible_members(actor, room, now);
    if (const auto* error = std::get_if<Error>(&result)) return *error;
    for (auto& view : std::get<std::vector<MemberView>>(result)) {
        if (view.member.user_id == actor) return std::move(view);
    }
    return Error{ErrorCode::forbidden, "not a room member"};
}

std::string random_key(const std::string& content_type) {
    unsigned char bytes[32];
    if (RAND_bytes(bytes, sizeof bytes) != 1) return {};
    static constexpr char digits[] = "0123456789abcdef";
    std::string key = "v1/";
    for (const auto byte : bytes) {
        key += digits[byte >> 4];
        key += digits[byte & 15];
    }
    return key + (content_type == "video/mp4" ? ".mp4" : content_type == "video/quicktime" ? ".mov" : content_type == "image/heic" ? ".heic" : content_type == "image/heif" ? ".heif" : content_type == "image/png" ? ".png" : ".jpg");
}
}

Result<AttachedPhoto> PhotoService::upload(const Id& actor, const Id& room,
    const Id& note_id, TimeMs written_at, Epoch epoch, std::string_view data, TimeMs now) {
    auto own = own_member(repository_, actor, room, now);
    if (const auto* error = std::get_if<Error>(&own)) return *error;
    const auto& view = std::get<MemberView>(own);
    if (!view.member.is_sharing) return Error{ErrorCode::sharing_off, "sharing is off"};
    if (view.member.sharing_epoch != epoch) return Error{ErrorCode::stale_update, "outdated sharing session"};
    if (!view.note) return Error{ErrorCode::not_found, "note not found"};
    if (view.note->id != note_id || view.note->written_at_ms != written_at ||
        view.note->sharing_epoch != epoch)
        return Error{ErrorCode::stale_update, "note changed before photo upload"};

    SanitizedPhoto image;
    const auto image_status = sanitize_photo(data, image);
    if (image_status == PhotoImageStatus::too_large)
        return Error{ErrorCode::photo_too_large, "photo exceeds 5 MiB"};
    if (image_status != PhotoImageStatus::ok)
        return Error{ErrorCode::invalid_argument, "invalid JPEG or PNG photo"};
    const auto key = random_key(image.content_type);
    if (key.empty()) return Error{ErrorCode::internal, "secure photo key generation failed"};

    // A delayed cleanup reservation exists before any remote object is written.
    // Upload timeout is much shorter than this grace period.
    auto reserved = repository_.reserve_photo_cleanup(key, now + 10LL * 60 * 1000);
    if (const auto* error = std::get_if<Error>(&reserved)) return *error;
    auto stored = storage_.upload(key, image);
    if (const auto* error = std::get_if<Error>(&stored)) return *error;
    auto attached = repository_.attach_photo(actor, room, note_id, written_at,
                                              PhotoRef{key, now}, epoch, now);
    if (const auto* error = std::get_if<Error>(&attached)) return *error;
    return AttachedPhoto{std::get<Note>(std::move(attached)), view.member.id};
}

Result<SanitizedPhoto> PhotoService::download(const Id& actor, const Id& room,
                                              const Id& member_id, TimeMs now) {
    auto first = visible_member(repository_, actor, room, member_id, now);
    if (const auto* error = std::get_if<Error>(&first)) return *error;
    const auto& before = std::get<MemberView>(first);
    if (!before.member.is_sharing || !before.note || !before.note->photo)
        return Error{ErrorCode::not_found, "photo not found"};
    const auto key = before.note->photo->key;
    auto image = storage_.download(key);
    if (const auto* error = std::get_if<Error>(&image)) return *error;

    // A share may have been disabled or the note replaced during download.
    auto again = visible_member(repository_, actor, room, member_id, now);
    if (const auto* error = std::get_if<Error>(&again)) return *error;
    const auto& after = std::get<MemberView>(again);
    if (!after.member.is_sharing || !after.note || !after.note->photo ||
        after.note->photo->key != key ||
        after.member.sharing_epoch != before.member.sharing_epoch)
        return Error{ErrorCode::not_found, "photo not found"};
    return std::get<SanitizedPhoto>(std::move(image));
}

Result<SanitizedPhoto> PhotoService::download_trip(const Id& actor,const Id& room,
    std::int64_t record_id,TimeMs now) {
    auto first=repository_.get_trip_photo(actor,room,record_id,now);
    if(const auto* e=std::get_if<Error>(&first))return *e;
    const auto key=std::get<PhotoRef>(first).key;
    auto image=storage_.download(key);
    if(const auto* e=std::get_if<Error>(&image))return *e;
    // Re-check revocation, deletion and expiry after storage I/O.
    const auto clock=std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    auto again=repository_.get_trip_photo(actor,room,record_id,std::max(now,clock));
    if(const auto* e=std::get_if<Error>(&again))return *e;
    if(std::get<PhotoRef>(again).key!=key)return Error{ErrorCode::not_found,"photo changed"};
    return std::get<SanitizedPhoto>(std::move(image));
}

Result<TripNote> PhotoService::upload_trip(const Id& actor,const Id& room,TimeMs captured,std::string_view data,TimeMs now,std::string_view content_type) {
    auto trip=repository_.get_trip(actor,room,now);
    if(const auto* e=std::get_if<Error>(&trip))return *e;
    const auto& value=std::get<TripDetail>(trip).trip.room;
    if(!value.ended_at_ms || captured<value.created_at_ms || captured>*value.ended_at_ms)return Error{ErrorCode::invalid_argument,"photo must be captured during this trip"};
    const bool video=content_type=="video/mp4" || content_type=="video/quicktime";
    const bool jpeg=content_type=="image/jpeg", png=content_type=="image/png";
    const bool heif=content_type=="image/heic" || content_type=="image/heif";
    if(!video && !jpeg && !png && !heif)return Error{ErrorCode::invalid_argument,"unsupported original media type"};
    if(data.empty() || data.size()>(video?200ULL:50ULL)*1024*1024)return Error{ErrorCode::photo_too_large,"original media exceeds size limit"};
    bool signature=false;
    if(jpeg)signature=data.size()>=3 && static_cast<unsigned char>(data[0])==0xff && static_cast<unsigned char>(data[1])==0xd8 && static_cast<unsigned char>(data[2])==0xff;
    if(png)signature=data.size()>=8 && data.substr(0,8)==std::string_view("\x89PNG\r\n\x1a\n",8);
    if(video || heif)signature=data.size()>=16 && data.substr(4,4)=="ftyp";
    if(!signature)return Error{ErrorCode::invalid_argument,"original media does not match its type"};
    // Explicit post-trip original sharing: preserve every byte, including EXIF/GPS.
    SanitizedPhoto image{std::string(data),std::string(content_type)};
    auto key=random_key(image.content_type);
    if(key.empty())return Error{ErrorCode::internal,"secure photo key generation failed"};
    auto reserve=repository_.reserve_photo_cleanup(key,now+10LL*60*1000);
    if(const auto* e=std::get_if<Error>(&reserve))return *e;
    auto stored=storage_.upload(key,image);
    if(const auto* e=std::get_if<Error>(&stored))return *e;
    return repository_.add_trip_photo(actor,room,captured,PhotoRef{key,now},now);
}

void PhotoService::collect_garbage(TimeMs now) {
    auto due = repository_.due_photo_cleanup(now);
    if (auto* keys = std::get_if<std::vector<std::string>>(&due)) {
        for (const auto& key : *keys) {
            if (std::holds_alternative<Unit>(storage_.remove(key)))
                (void)repository_.finish_photo_cleanup(key);
        }
    }
}
} // namespace gommanna
