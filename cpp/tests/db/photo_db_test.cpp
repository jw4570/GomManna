#include "environment.hpp"
#include "photo_service.hpp"
#include "stb_image_write.h"

#include <chrono>
#include <cstdlib>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>

using namespace gommanna;
namespace {
TimeMs now_ms() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
}
void check(bool ok, const char* msg) { if (!ok) throw std::runtime_error(msg); }
template<class T> T value(Result<T> result, const char* msg) {
    if (std::holds_alternative<Error>(result)) throw std::runtime_error(msg);
    return std::get<T>(std::move(result));
}
std::string hash_for(std::uint64_t number) {
    std::ostringstream s; s << std::hex << std::setfill('0') << std::setw(64) << number; return s.str();
}
void append(void* context, void* data, int size) {
    static_cast<std::string*>(context)->append(static_cast<char*>(data), size);
}
class MemoryStorage final : public PhotoStorage {
public:
    std::map<std::string, SanitizedPhoto> objects;
    std::function<void()> after_upload;
    std::function<void()> after_download;
    bool fail_remove{};
    Result<Unit> upload(const std::string& key, const SanitizedPhoto& data) override {
        objects[key]=data; if(after_upload) after_upload(); return Unit{};
    }
    Result<SanitizedPhoto> download(const std::string& key) override {
        if(!objects.contains(key)) return Error{ErrorCode::storage_unavailable,"missing"};
        auto result=objects.at(key);
        if(after_download) after_download();
        return result;
    }
    Result<Unit> remove(const std::string& key) override {
        if(fail_remove) return Error{ErrorCode::storage_unavailable,"simulated outage"};
        objects.erase(key); return Unit{};
    }
};
struct RoomCleanup {
    IRepository* repo{};
    Id host, room;
    ~RoomCleanup() { if(repo && !host.empty() && !room.empty()) (void)repo->end_room(host, room, now_ms()); }
};
}

int main() {
    const auto* run = std::getenv("GOMMANNA_RUN_HTTP_DB_INTEGRATION");
    if (!run || std::string(run)!="1" || !std::getenv("GOMMANNA_ENV_FILE")) return 77;
    try {
        const auto env=http_config::load_file();
        const auto url=http_config::get(env,"GOMMANNA_DATABASE_URL");
        auto db=value(make_postgres_repository({url}),"DB connection");
        auto rooms=make_room_service(*db);
        RoomCleanup cleanup{db.get()};
        auto now=now_ms();
        const auto host=value(db->create_guest(hash_for(static_cast<std::uint64_t>(now)*100+31),
            now,now+kGuestSessionTtlMs),"host");
        const auto guest=value(db->create_guest(hash_for(static_cast<std::uint64_t>(now)*100+32),
            now,now+kGuestSessionTtlMs),"guest");
        auto room=value(rooms->create_room(host.id,"photo DB test","host",now),"room");
        cleanup.host=host.id; cleanup.room=room.room.id;
        value(rooms->join_room(guest.id,room.room.invite_code,"guest",now),"join");
        value(db->set_sharing(host.id,room.room.id,true,now),"sharing");
        auto note=value(db->save_note(host.id,room.room.id,{"synthetic",1},now),"note");
        const unsigned char pixels[]={255,0,0, 0,255,0, 0,0,255, 255,255,255};
        std::string png;
        check(stbi_write_png_to_func(append,&png,2,2,3,pixels,6)!=0,"PNG fixture");
        MemoryStorage storage;
        PhotoService photos(*db,storage);
        auto attached=value(photos.upload(host.id,room.room.id,note.id,note.written_at_ms,1,png,now),"photo attach");
        check(attached.note.photo.has_value() && storage.objects.size()==1,"photo stored");
        value(photos.download(guest.id,room.room.id,room.member.id,now),"authorized photo");
        value(db->set_sharing(host.id,room.room.id,false,now),"disable");
        check(std::holds_alternative<Error>(photos.download(guest.id,room.room.id,room.member.id,now)),"OFF hides photo");
        value(db->set_sharing(host.id,room.room.id,true,now),"resume");
        check(std::holds_alternative<Error>(photos.download(guest.id,room.room.id,room.member.id,now)),"old epoch hidden");
        note=value(db->save_note(host.id,room.room.id,{"new",2},now+10),"replace note");
        photos.collect_garbage(now_ms()+1000);
        check(storage.objects.size()==1,"historical note keeps old photo alive");
        storage.after_upload=[&]{ (void)db->set_sharing(host.id,room.room.id,false,now+20); };
        auto raced=photos.upload(host.id,room.room.id,note.id,note.written_at_ms,2,png,now+20);
        check(std::holds_alternative<Error>(raced) && std::get<Error>(raced).code==ErrorCode::sharing_off,
              "OFF during upload must reject attachment");
        check(storage.objects.size()==2,"unattached object plus historical photo retained");
        photos.collect_garbage(now+20+10LL*60*1000);
        check(storage.objects.size()==1,"only unreferenced reserved object cleaned after grace period");
        storage.after_upload={};
        value(db->set_sharing(host.id,room.room.id,true,now+30),"resume for retention");
        note=value(db->save_note(host.id,room.room.id,{"retain photo",3},now+31),"retained note");
        value(photos.upload(host.id,room.room.id,note.id,note.written_at_ms,3,png,now+32),"retained upload");
        const auto ended=now+40;
        value(db->end_room(host.id,room.room.id,ended),"end photo room");
        auto history=value(db->get_trip_notes(host.id,room.room.id,0,200,ended),"own trip notes");
        auto record=history.notes.back().record_id;
        check(std::holds_alternative<Error>(photos.download_trip(guest.id,room.room.id,record,ended)),"default OFF hides trip photo");
        value(db->set_trip_sharing(host.id,room.room.id,true,ended),"share trip photo");
        value(photos.download_trip(guest.id,room.room.id,record,ended),"authorized trip photo");
        storage.after_download=[&]{ value(db->set_trip_sharing(host.id,room.room.id,false,ended),"revoke during download"); };
        check(std::holds_alternative<Error>(photos.download_trip(guest.id,room.room.id,record,ended)),"revoked during storage I/O must not return image");
        storage.after_download={};

        check(std::holds_alternative<Error>(photos.upload_trip(host.id,room.room.id,now-1,png,ended,"image/png")),"album rejects out-of-period capture");
        check(std::holds_alternative<Error>(photos.upload_trip(host.id,room.room.id,now,"bad media",ended)),"album rejects invalid bytes");
        auto album=value(photos.upload_trip(host.id,room.room.id,now+5,png,ended,"image/png"),"post-trip selected photo");
        check(storage.objects.size()==3,"album object stored independently of live note");
        check(storage.objects.at(album.note.photo->key).bytes==png,"original album bytes preserved");
        const std::string original_mov=std::string("\0\0\0\x18",4)+"ftypqt  "+std::string(4,'\0')+"GPS:+37.5+127.0;device:test;original";
        auto movie=value(photos.upload_trip(host.id,room.room.id,now+6,original_mov,ended,"video/quicktime"),"original MOV upload");
        auto movie_bytes=value(photos.download_trip(host.id,room.room.id,movie.record_id,ended),"original MOV download");
        check(movie_bytes.bytes==original_mov && movie_bytes.content_type=="video/quicktime","original video metadata and bytes unchanged");
        value(db->delete_trip_note(host.id,room.room.id,movie.record_id,ended),"delete original movie");
        value(photos.download_trip(host.id,room.room.id,album.record_id,ended),"own album download");
        value(db->delete_trip_note(host.id,room.room.id,album.record_id,ended),"delete selected album photo");
        photos.collect_garbage(ended+1000);
        check(storage.objects.size()==2,"album delete queues actual object cleanup");

        value(db->collect_expired_data(ended+kRetentionMs-1),"before photo deadline");
        photos.collect_garbage(ended+kRetentionMs-1);
        check(storage.objects.size()==2,"end retains current and historical photos for 48 hours");
        value(db->collect_expired_data(ended+kRetentionMs),"photo deadline");
        photos.collect_garbage(ended+kRetentionMs);
        check(storage.objects.empty(),"retention purges physical photo via queue");

        auto next=value(rooms->create_room(host.id,"account erasure","host",now+50),"account room");
        value(rooms->join_room(guest.id,next.room.invite_code,"guest",now+51),"account guest");
        value(db->set_sharing(host.id,next.room.id,true,now+52),"account share");
        note=value(db->save_note(host.id,next.room.id,{"erase photo",1},now+53),"account note");
        value(photos.upload(host.id,next.room.id,note.id,note.written_at_ms,1,png,now+54),"account upload");
        value(db->delete_user(host.id,now+55),"account deletion");
        storage.fail_remove=true;
        photos.collect_garbage(now_ms()+1000);
        check(storage.objects.size()==1,"storage outage retains queued object for retry");
        check(!value(db->due_photo_cleanup(now_ms()+1000),"retry queue").empty(),"cleanup survives storage failure");
        storage.fail_remove=false;
        photos.collect_garbage(now_ms()+1000);
        check(storage.objects.empty(),"account deletion removes physical photo after retry");
        check(value(db->get_room(guest.id,next.room.id),"other user room").host_id==guest.id,"other user preserved");
        value(db->delete_user(guest.id,now+56),"cleanup account guest");
        std::cout << "PASS: real DB photo attachment, 48h retention, account erasure and retryable object cleanup\n";
        return 0;
    } catch(const std::exception& error) {
        std::cerr << "FAIL: " << error.what() << "\n";
        return 1;
    }
}
