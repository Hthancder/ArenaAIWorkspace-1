#include "stubs.h"
#include <cassert>
#include <iostream>
#include <string>
#include <vector>
// Nguyên mẫu công khai trong bản thật được khai báo ở header; bài test khai báo
// trực tiếp để tránh phụ thuộc Arduino.
void parseCommand(const char *text, char *out, size_t outSize);
bool extractMacArgument(const char *text, char *out, size_t outSize);
bool isAllowedChat(const char *configuredChatId, int64_t incomingChatId);
// The refusal reasons live in telegram_wol.h, which pulls in Arduino. Mirror the
// enum and the threshold here, and let prepare.py prove they match the header.
enum StartResult : uint8_t { kStartOk = 0, kStartNoCredentials, kStartLowRam, kStartTaskFailed };
constexpr uint32_t kMinInternalHeap = 48000;
StartResult precheck(bool credentialsPresent, uint32_t internalHeapFree);
String httpBody(const String &raw);
#include "logic.inc"

int main() {
    char buf[32];

    // 1) Bắt đúng tên lệnh, có và không có @BotName, chữ hoa
    parseCommand("/wake AA:BB:CC:DD:EE:FF", buf, sizeof(buf));  assert(strcmp(buf,"wake")==0);
    parseCommand("/wake@MyWolBot AA:BB", buf, sizeof(buf));     assert(strcmp(buf,"wake")==0);
    parseCommand("/WAKE", buf, sizeof(buf));                     assert(strcmp(buf,"wake")==0);
    parseCommand("/help", buf, sizeof(buf));                     assert(strcmp(buf,"help")==0);
    parseCommand("hello", buf, sizeof(buf));                     assert(buf[0]=='\0');
    parseCommand("", buf, sizeof(buf));                          assert(buf[0]=='\0');
    parseCommand(nullptr, buf, sizeof(buf));                     assert(buf[0]=='\0');
    parseCommand("   /status", buf, sizeof(buf));                assert(strcmp(buf,"status")==0);
    std::cout << "parseCommand: 8 ca OK\n";

    // 2) Tên lệnh quá dài phải bị cắt an toàn, không tràn buffer
    char tiny[4];
    parseCommand("/verylongcommandname", tiny, sizeof(tiny));
    assert(strlen(tiny) == 3);
    std::cout << "parseCommand: cat an toan (3 ky tu) OK\n";

    // 3) Lấy MAC: đúng lệnh, có @Bot, và không lấy sai khi lệnh không có MAC
    assert(extractMacArgument("/wake AA:BB:CC:DD:EE:FF", buf, sizeof(buf)));
    assert(strcmp(buf,"AA:BB:CC:DD:EE:FF")==0);
    assert(extractMacArgument("/wake@MyWolBot aabbccddeeff", buf, sizeof(buf)));
    assert(strcmp(buf,"aabbccddeeff")==0);
    assert(extractMacArgument("/wake   11-22-33-44-55-66   ", buf, sizeof(buf)));
    assert(strcmp(buf,"11-22-33-44-55-66")==0);
    assert(!extractMacArgument("/wake", buf, sizeof(buf)));          // thiếu tham số
    assert(!extractMacArgument("/help", buf, sizeof(buf)));
    std::cout << "extractMacArgument: 6 ca OK\n";

    // 4) Lọc chat id: chỉ đúng chủ bot. Đây là hàng rào an toàn chính.
    assert(isAllowedChat("123456789", 123456789));
    assert(!isAllowedChat("123456789", 123456788));
    assert(!isAllowedChat("123456789", 0));
    assert(!isAllowedChat("", 123456789));         // chưa cấu hình => từ chối hết
    assert(!isAllowedChat(nullptr, 123456789));
    // id âm (group chat) phải so sánh được
    assert(isAllowedChat("-1009876543210", -1009876543210LL));
    assert(!isAllowedChat("-1009876543210", 1009876543210LL));
    std::cout << "isAllowedChat: 7 ca OK (ke ca group id am)\n";

    // 5) Ly do tu choi phai dung. Truoc day moi truong hop deu bao "low RAM?",
    //    ke ca khi thieu token -- nguoi dung di tim sai cho.
    assert(precheck(false, 1000000) == kStartNoCredentials); // thieu token/chat id
    assert(precheck(true, kMinInternalHeap - 1) == kStartLowRam);
    assert(precheck(true, kMinInternalHeap) == kStartOk);    // dung nguong la du
    assert(precheck(true, 400000) == kStartOk);
    // PSRAM khong duoc tinh: du "tong heap" lon nhung noi bo thieu van phai chan.
    assert(precheck(true, 10000) == kStartLowRam);
    std::cout << "precheck: 5 ca OK (ly do tu choi dung)\n";

    // 6) Tach body khoi HTTP response. Day la loi lam bot "chay ma im":
    //    deserializeJson() va indexOf() nhan ca header + phan chunked.
    {
        // Chunked, nhu Telegram tra ve that.
        String raw(
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: application/json\r\n"
            "Transfer-Encoding: chunked\r\n\r\n"
            "22\r\n{\"ok\":true,\"result\":[{\"update_id\":\r\n"
            "4\r\n1}]}\r\n"
            "0\r\n\r\n");
        String body = httpBody(raw);
        assert(body == "{\"ok\":true,\"result\":[{\"update_id\":1}]}");
        std::cout << "httpBody: chunked -> " << body.c_str() << "\n";
    }
    {
        // Khong chunked: body phai nguyen ven, header bi bo.
        String raw("HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n{\"ok\":true}");
        assert(httpBody(raw) == "{\"ok\":true}");
    }
    {
        // Header khong co body => rong, khong phai chuoi rac.
        assert(httpBody(String("HTTP/1.1 401 Unauthorized\r\n\r\n")).length() == 0);
        assert(httpBody(String("rac khong phai http")).length() == 0);
    }
    {
        // Chunk khai bao dai hon du lieu that: phai cat theo du lieu co, khong tran.
        String raw("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nff\r\nabc");
        assert(httpBody(raw) == "abc");
        // Chunk 0 ket thuc, khong doc tiep phan rac phia sau.
        String raw2("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\nRAC");
        assert(httpBody(raw2) == "abc");
    }
    {
        // Framing la: chi co LF. Truoc day ham doi hoi CRLFCRLF va tra body RONG,
        // nen tang tren bao 'HTTP 0, error_code 0'.
        String raw("HTTP/1.1 401 Unauthorized\nContent-Length: 36\n\n{\"ok\":false,\"error_code\":401}");
        assert(httpBody(raw) == "{\"ok\":false,\"error_code\":401}");
    }
    {
        // Khong co header terminator nhung body da ro la JSON: van phai doc duoc.
        String raw("HTTP/1.1 401 Unauthorized\r\nContent-Length: 36\r\n{\"ok\":false}");
        assert(httpBody(raw) == "{\"ok\":false}");
    }
    {
        // Chunk khai bao SAI kich thuoc: duoi '\r\n0\r\n\r\n' tung dinh vao JSON.
        String raw(
            "HTTP/1.1 401 Unauthorized\r\nTransfer-Encoding: chunked\r\n\r\n"
            "54\r\n{\"ok\":false,\"error_code\":401}\r\n0\r\n\r\n");
        String body = httpBody(raw);
        assert(body == "{\"ok\":false,\"error_code\":401}");
    }
    std::cout << "httpBody: 9 ca OK (chunked, LF, khong header, sai size, rong, tran, ket thuc)\n";

    std::cout << "ALL TELEGRAM TESTS PASSED\n";
    return 0;
}
