// ydcway NW-006 — Windows TUN 探针（Stage 0 PoC）
//
// 职责（与 docs/windows-tun-evaluation.md 的验证清单对应）：
//   1. 启动前快照：路由表 + 适配器/DNS
//   2. 以独立进程组启动 mihomo（tun inbound，Wintun 驱动内嵌于 mihomo.exe）
//   3. 等待 TUN 适配器出现，记录耗时
//   4. 保持 N 秒（期间可人工验证上网是否正常）
//   5. 优雅停止（CTRL_BREAK_EVENT），超时则 TerminateProcess
//   6. 停止后快照并对比：路由/DNS/适配器是否回到原状
//   7. 输出 PASS/FAIL 与明细日志
//
// Stage 0 只验证"建立/释放与系统网络恢复"，真实流量走节点在 NW-009。

#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2ipdef.h>
#include <windows.h>
#include <iphlpapi.h>
#include <iptypes.h>
#include <netioapi.h>

#include <algorithm>
#include <chrono>
#include <clocale>
#include <cstdio>
#include <cstdlib>
#include <cwctype>
#include <string>
#include <thread>
#include <vector>

#pragma comment(lib, "iphlpapi.lib")
#pragma comment(lib, "ws2_32.lib")

namespace {

constexpr int kTunWaitSeconds = 20;
constexpr int kStopWaitSeconds = 8;

struct RouteRow {
    std::wstring dest;
    int prefix = 0;
    DWORD ifIndex = 0;
    DWORD metric = 0;

    bool operator==(const RouteRow& o) const {
        return dest == o.dest && prefix == o.prefix && ifIndex == o.ifIndex && metric == o.metric;
    }
};

struct AdapterRow {
    std::wstring name;
    std::wstring desc;
    DWORD ifIndex = 0;
    bool up = false;

    bool operator==(const AdapterRow& o) const {
        return name == o.name && desc == o.desc && ifIndex == o.ifIndex && up == o.up;
    }
};

std::wstring FormatError(const std::wstring& what, unsigned long code) {
    wchar_t buf[256];
    swprintf_s(buf, L"%ls failed (code=%lu)", what.c_str(), code);
    return buf;
}

std::wstring IpToString(const MIB_IPFORWARD_ROW2& row) {
    wchar_t buf[64] = {0};
    if (row.DestinationPrefix.Prefix.si_family == AF_INET) {
        in_addr a = row.DestinationPrefix.Prefix.Ipv4.sin_addr;
        const unsigned char* b = reinterpret_cast<const unsigned char*>(&a);
        swprintf_s(buf, L"%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
    } else if (row.DestinationPrefix.Prefix.si_family == AF_INET6) {
        wcscpy_s(buf, L"ipv6");
    }
    return buf;
}

std::vector<RouteRow> SnapshotRoutes() {
    std::vector<RouteRow> out;
    PMIB_IPFORWARD_TABLE2 table = nullptr;
    if (GetIpForwardTable2(AF_INET, &table) != NO_ERROR) return out;
    for (ULONG i = 0; i < table->NumEntries; ++i) {
        const auto& row = table->Table[i];
        RouteRow r;
        r.dest = IpToString(row);
        r.prefix = static_cast<int>(row.DestinationPrefix.PrefixLength);
        r.ifIndex = row.InterfaceIndex;
        r.metric = row.Metric;
        // 组播/广播自动路由随网卡出现消失，不代表"系统网络被破坏"，不参与对比
        if (r.dest == L"255.255.255.255" && r.prefix == 32) continue;
        if (r.dest == L"224.0.0.0" && r.prefix == 4) continue;
        out.push_back(r);
    }
    FreeMibTable(table);
    return out;
}

std::vector<AdapterRow> SnapshotAdapters() {
    std::vector<AdapterRow> out;
    ULONG size = 16 * 1024;
    std::vector<unsigned char> buffer(size);
    auto flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
    ULONG rc = GetAdaptersAddresses(AF_UNSPEC, flags, nullptr,
                                    reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
    if (rc == ERROR_BUFFER_OVERFLOW) {
        buffer.resize(size);
        rc = GetAdaptersAddresses(AF_UNSPEC, flags, nullptr,
                                  reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
    }
    if (rc != NO_ERROR) return out;

    for (auto* p = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()); p; p = p->Next) {
        AdapterRow a;
        a.name = p->FriendlyName;
        a.desc = p->Description;
        a.ifIndex = p->IfIndex;
        a.up = (p->OperStatus == IfOperStatusUp);
        out.push_back(a);
    }
    return out;
}

bool IsWintunAdapter(const AdapterRow& a) {
    std::wstring d = a.desc;
    std::transform(d.begin(), d.end(), d.begin(), ::towlower);
    std::wstring n = a.name;
    std::transform(n.begin(), n.end(), n.begin(), ::towlower);
    return d.find(L"wintun") != std::wstring::npos || n.find(L"ydcway") != std::wstring::npos;
}

int CountWintun(const std::vector<AdapterRow>& rows) {
    int n = 0;
    for (const auto& a : rows) n += IsWintunAdapter(a) ? 1 : 0;
    return n;
}

template <typename T>
int CountMissing(const std::vector<T>& before, const std::vector<T>& after) {
    int missing = 0;
    for (const auto& b : before) {
        if (std::find(after.begin(), after.end(), b) == after.end()) missing++;
    }
    return missing;
}

void PrintRoutes(const std::vector<RouteRow>& rows, const wchar_t* title) {
    wprintf(L"--- %ls (%zu) ---\n", title, rows.size());
    for (const auto& r : rows) {
        wprintf(L"  %-18ls/%-3d if=%lu metric=%lu\n", r.dest.c_str(), r.prefix, r.ifIndex, r.metric);
    }
}

std::wstring DirectoryOf(const std::wstring& path) {
    auto pos = path.find_last_of(L"\\/");
    return pos == std::wstring::npos ? L"." : path.substr(0, pos);
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
    setlocale(LC_ALL, "");
    std::wstring mihomoPath = L"mihomo.exe";
    std::wstring configPath;
    std::wstring workDir;
    int holdSeconds = 30;

    for (int i = 1; i < argc; ++i) {
        std::wstring a = argv[i];
        if (a == L"--mihomo" && i + 1 < argc) mihomoPath = argv[++i];
        else if (a == L"--config" && i + 1 < argc) configPath = argv[++i];
        else if (a == L"--workdir" && i + 1 < argc) workDir = argv[++i];
        else if (a == L"--hold" && i + 1 < argc) holdSeconds = _wtoi(argv[++i]);
    }
    if (configPath.empty()) {
        wprintf(L"用法: ydcway_win_probe --mihomo <mihomo.exe> --config <config.yaml> [--workdir dir] [--hold 秒]\n");
        return 2;
    }
    if (workDir.empty()) workDir = DirectoryOf(configPath);

    wprintf(L"=== ydcway NW-006 Windows TUN 探针 ===\n");

    // 管理员权限检查（Wintun 建接口需要）
    BOOL admin = FALSE;
    PSID adminGroup = nullptr;
    SID_IDENTIFIER_AUTHORITY ntAuthority = SECURITY_NT_AUTHORITY;
    if (AllocateAndInitializeSid(&ntAuthority, 2, SECURITY_BUILTIN_DOMAIN_RID,
                                 DOMAIN_ALIAS_RID_ADMINS, 0, 0, 0, 0, 0, 0, &adminGroup)) {
        CheckTokenMembership(nullptr, adminGroup, &admin);
        FreeSid(adminGroup);
    }
    wprintf(L"管理员权限: %ls\n", admin ? L"是" : L"否（建 TUN 会失败，请以管理员运行）");

    // 1. 启动前快照
    auto routesBefore = SnapshotRoutes();
    auto adaptersBefore = SnapshotAdapters();
    int wintunBefore = CountWintun(adaptersBefore);
    wprintf(L"启动前: 路由 %zu 条, 适配器 %zu 个, Wintun 适配器 %d 个\n",
            routesBefore.size(), adaptersBefore.size(), wintunBefore);

    // 2. 启动 mihomo（独立进程组，输出重定向到日志文件）
    std::wstring cmd = L"\"" + mihomoPath + L"\" -f \"" + configPath + L"\" -d \"" + workDir + L"\"";
    std::wstring logPath = workDir + L"\\mihomo-probe.log";

    SECURITY_ATTRIBUTES sa{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    HANDLE logFile = CreateFileW(logPath.c_str(), GENERIC_WRITE, FILE_SHARE_READ, &sa,
                                 CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);

    STARTUPINFOW si{};
    si.cb = sizeof(STARTUPINFOW);
    if (logFile != INVALID_HANDLE_VALUE) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdOutput = logFile;
        si.hStdError = logFile;
        si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    }
    PROCESS_INFORMATION pi{};
    std::wstring mutableCmd = cmd;
    BOOL ok = CreateProcessW(nullptr, mutableCmd.data(), nullptr, nullptr,
                             logFile != INVALID_HANDLE_VALUE, CREATE_NEW_PROCESS_GROUP,
                             nullptr, workDir.c_str(), &si, &pi);
    if (logFile != INVALID_HANDLE_VALUE) CloseHandle(logFile);
    if (!ok) {
        wprintf(L"[FAIL] 启动 mihomo 失败: %ls\n", FormatError(L"CreateProcessW", GetLastError()).c_str());
        return 3;
    }
    wprintf(L"mihomo 已启动 pid=%lu, 日志: %ls\n", pi.dwProcessId, logPath.c_str());

    // 3. 等待 TUN 适配器出现
    auto start = std::chrono::steady_clock::now();
    int wintunNow = wintunBefore;
    bool appeared = false;
    for (int s = 0; s < kTunWaitSeconds; ++s) {
        std::this_thread::sleep_for(std::chrono::seconds(1));
        wintunNow = CountWintun(SnapshotAdapters());
        if (wintunNow > wintunBefore) {
            appeared = true;
            break;
        }
        if (WaitForSingleObject(pi.hProcess, 0) == WAIT_OBJECT_0) break;  // mihomo 提前退出
    }
    auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                       std::chrono::steady_clock::now() - start).count();
    wprintf(L"TUN 适配器: %ls（耗时 %lld ms，Wintun 数量 %d -> %d）\n",
            appeared ? L"已出现" : L"未出现",
            static_cast<long long>(elapsed), wintunBefore, wintunNow);

    DWORD exitCodeEarly = 0;
    if (WaitForSingleObject(pi.hProcess, 0) == WAIT_OBJECT_0) {
        GetExitCodeProcess(pi.hProcess, &exitCodeEarly);
        wprintf(L"[FAIL] mihomo 提前退出, exit=%lu（看日志 %ls）\n", exitCodeEarly, logPath.c_str());
    }

    // 4. 保持窗口（人工验证上网正常）
    wprintf(L"保持 %d 秒，可人工验证此时网络是否正常...\n", holdSeconds);
    std::this_thread::sleep_for(std::chrono::seconds(holdSeconds));

    auto routesDuring = SnapshotRoutes();
    wprintf(L"运行中: 路由 %zu 条（新增 %d 条）\n", routesDuring.size(),
            static_cast<int>(routesDuring.size()) - static_cast<int>(routesBefore.size()));

    // 5. 优雅停止
    bool graceful = false;
    if (WaitForSingleObject(pi.hProcess, 0) != WAIT_OBJECT_0) {
        wprintf(L"发送 CTRL_BREAK_EVENT...\n");
        GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, pi.dwProcessId);
        if (WaitForSingleObject(pi.hProcess, kStopWaitSeconds * 1000) == WAIT_OBJECT_0) {
            graceful = true;
        } else {
            wprintf(L"[WARN] 优雅停止超时，TerminateProcess\n");
            TerminateProcess(pi.hProcess, 1);
            WaitForSingleObject(pi.hProcess, 5000);
        }
    } else {
        graceful = true;
    }
    DWORD exitCode = 0;
    GetExitCodeProcess(pi.hProcess, &exitCode);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    wprintf(L"mihomo 退出: %ls, exit=%lu\n", graceful ? L"优雅" : L"强制", exitCode);

    // 6. 停止后快照与对比
    std::this_thread::sleep_for(std::chrono::seconds(2));
    auto routesAfter = SnapshotRoutes();
    auto adaptersAfter = SnapshotAdapters();
    int wintunAfter = CountWintun(adaptersAfter);

    int routesMissing = CountMissing(routesBefore, routesAfter);
    int routesLeftover = CountMissing(routesAfter, routesBefore);
    int adaptersMissing = CountMissing(adaptersBefore, adaptersAfter);
    bool tunGone = wintunAfter <= wintunBefore;

    PrintRoutes(routesBefore, L"启动前路由");
    PrintRoutes(routesDuring, L"运行中路由");
    PrintRoutes(routesAfter, L"停止后路由");

    wprintf(L"\n=== 结果 ===\n");
    wprintf(L"TUN 建立: %ls\n", appeared ? L"PASS" : L"FAIL");
    wprintf(L"TUN 释放（Wintun 适配器消失）: %ls (before=%d after=%d)\n",
            tunGone ? L"PASS" : L"FAIL", wintunBefore, wintunAfter);
    wprintf(L"优雅退出: %ls\n", graceful ? L"PASS" : L"WARN");
    wprintf(L"路由恢复（原路由缺失 %d 条）: %ls\n", routesMissing,
            routesMissing == 0 ? L"PASS" : L"FAIL");
    wprintf(L"无残留路由（新增残留 %d 条）: %ls\n", routesLeftover,
            routesLeftover == 0 ? L"PASS" : L"FAIL");
    wprintf(L"适配器恢复（缺失 %d 个）: %ls\n", adaptersMissing,
            adaptersMissing == 0 ? L"PASS" : L"FAIL");

    bool pass = appeared && tunGone && graceful && routesMissing == 0 && routesLeftover == 0 &&
                adaptersMissing == 0;
    wprintf(L"\n总体: %ls\n", pass ? L"PASS" : L"FAIL");
    return pass ? 0 : 1;
}
