#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0037-connectivity-stop-on-missing-tcp-diag-dump-handler.patch"
grep -Fq 'nlFamily == NETLINK_INET_DIAG && msgClass.equals(InetDiagMessage.class)' "$patch"
grep -Fq 'throw new InetDiagMessage.TcpDumpUnavailableException();' "$patch"
grep -Fq 'catch (TcpDumpUnavailableException e)' "$patch"
grep -Fq 'sRoydTcpDumpUnavailableReported.compareAndSet(false, true)' "$patch"
if grep -Eq '^[-+][^-+].*(sendNetlinkDestroyRequest|closeSocketQuietly|recvMessage\(|IO_TIMEOUT_MS)' "$patch"; then
  printf '%s\n' 'The inet-diag patch changes socket destruction, closure or the receive deadline' >&2
  exit 1
fi

if [ -z "${ROYD_TEST_JAVA_HOME:-}" ]; then
  printf '%s\n' 'Java execution skipped: set ROYD_TEST_JAVA_HOME for the inet-diag reply contract'
  exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
cat >"$tmp/InetDiagTest.java" <<'JAVA'
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

class InetDiagTest {
    static final int AF_INET = 2, AF_INET6 = 10, IPPROTO_TCP = 6, ENOENT = 2;
    static final short NLMSG_ERROR = 2, SOCK_DIAG_BY_FAMILY = 20;
    static final int NLM_F_REQUEST = 1, NLM_F_DUMP = 768;
    static int probeError, probes;
    static String marker;

    static class System {
        static String getenv(String key) {
            check(key.equals("ROYD_CONTAINER"));
            return marker;
        }
    }
    static class ErrnoException extends Exception {
        final int errno;
        ErrnoException(int errno) { this.errno = errno; }
    }
    static class Os {
        static void stat(String path) throws ErrnoException {
            check(path.equals("/sys/fs/selinux/enforce"));
            probes++;
            if (probeError != 0) throw new ErrnoException(probeError);
        }
    }
    static class StructInetDiagReqV2 { static final int STRUCT_SIZE = 56; }
    static class StructNlMsgHdr {
        static final int STRUCT_SIZE = 16;
        int nlmsg_len, nlmsg_seq;
        short nlmsg_type, nlmsg_flags;
        static StructNlMsgHdr parse(ByteBuffer bytes) {
            StructNlMsgHdr header = new StructNlMsgHdr();
            header.nlmsg_len = bytes.getInt();
            header.nlmsg_type = bytes.getShort();
            header.nlmsg_flags = bytes.getShort();
            header.nlmsg_seq = bytes.getInt();
            bytes.getInt(); // nlmsg_pid
            return header;
        }
    }
    static class StructNlMsgErr {
        int error = -ENOENT;
        StructNlMsgHdr msg;
    }
    static class NetlinkMessage {
        final StructNlMsgHdr header = new StructNlMsgHdr();
        StructNlMsgHdr getHeader() { return header; }
    }
    static class NetlinkErrorMessage extends NetlinkMessage {
        StructNlMsgErr error = new StructNlMsgErr();
        StructNlMsgErr getNlMsgError() { return error; }
    }
JAVA
awk '/^\+    static boolean isRoydMissingTcpDumpHandler\(/ { copy = 1 }
     copy { print substr($0, 2) }
     copy && /^\+    }$/ { exit }' "$patch" >>"$tmp/InetDiagTest.java"
cat >>"$tmp/InetDiagTest.java" <<'JAVA'
    static void check(boolean valid) { if (!valid) throw new AssertionError(); }

    static ByteBuffer dump(int family, int protocol) {
        ByteBuffer request = ByteBuffer.allocate(72).order(ByteOrder.nativeOrder());
        request.putInt(72).putShort(SOCK_DIAG_BY_FAMILY).putShort((short) 769)
               .putInt(9).putInt(0).put((byte) family).put((byte) protocol);
        return request;
    }

    static NetlinkErrorMessage reply(ByteBuffer request) {
        NetlinkErrorMessage reply = new NetlinkErrorMessage();
        reply.header.nlmsg_type = NLMSG_ERROR;
        reply.header.nlmsg_seq = 9;
        reply.error.msg = StructNlMsgHdr.parse(request.duplicate()
                .order(ByteOrder.nativeOrder()).position(0));
        return reply;
    }

    public static void main(String[] args) {
        for (String value : new String[] {null, "", "0", "01", "1 ", "1"}) {
            for (int errno : new int[] {0, ENOENT, 5, 13, 20}) {
                marker = value;
                probeError = errno;
                probes = 0;
                for (int family : new int[] {AF_INET, AF_INET6, 1}) {
                    for (int protocol : new int[] {IPPROTO_TCP, 17}) {
                        ByteBuffer request = dump(family, protocol);
                        boolean tcp = family != 1 && protocol == IPPROTO_TCP;
                        check(isRoydMissingTcpDumpHandler(request.array(), reply(request))
                                == ("1".equals(value) && errno == ENOENT && tcp));
                    }
                }
                check(probes == ("1".equals(value) ? 2 : 0));
            }
        }

        marker = "1";
        probeError = ENOENT;
        ByteBuffer request = dump(AF_INET, IPPROTO_TCP);
        NetlinkErrorMessage error = reply(request);
        check(isRoydMissingTcpDumpHandler(request.array(), error));
        check(!isRoydMissingTcpDumpHandler(new byte[71], error));
        check(!isRoydMissingTcpDumpHandler(request.array(), new NetlinkMessage()));
        error.header.nlmsg_type = 3;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error = null;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error.msg = null;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        for (int errno : new int[] {0, -5, -13, -95}) {
            error = reply(request);
            error.error.error = errno;
            check(!isRoydMissingTcpDumpHandler(request.array(), error));
        }
        error = reply(request);
        error.header.nlmsg_seq++;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error.msg.nlmsg_seq++;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error.msg.nlmsg_len--;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error.msg.nlmsg_type = 21;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        error = reply(request);
        error.error.msg.nlmsg_flags = NLM_F_REQUEST;
        check(!isRoydMissingTcpDumpHandler(request.array(), error));
        java.lang.System.out.println("Android 16 TCP diag gate, reply matching and failure controls passed");
    }
}
JAVA
"$ROYD_TEST_JAVA_HOME/bin/javac" -d "$tmp" "$tmp/InetDiagTest.java"
"$ROYD_TEST_JAVA_HOME/bin/java" -cp "$tmp" InetDiagTest
