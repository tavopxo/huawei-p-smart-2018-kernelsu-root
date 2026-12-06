/* Minimal classic "su" for a rooted Android system partition.
 * No daemon, no permission manager: any caller becomes uid 0 / gid 0.
 * This is intentional per explicit user instruction: full, unconditional
 * root for every app on this device, since persist.sys.root_access is
 * already "ADB only" (adb-level) and SELinux is forced Permissive at
 * boot by an injected init.rc rule — see local-root.rc.
 */
#include <unistd.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    setresgid(0, 0, 0);
    setresuid(0, 0, 0);

    const char *shell = "/system/bin/sh";

    if (argc >= 3 && strcmp(argv[1], "-c") == 0) {
        execl(shell, "sh", "-c", argv[2], (char *)NULL);
    } else if (argc >= 2) {
        /* su <user> or su --help etc: ignore args, just give a root shell */
        execl(shell, "sh", (char *)NULL);
    } else {
        execl(shell, "sh", (char *)NULL);
    }
    _exit(127);
}
