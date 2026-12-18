# Phase 1 · VirGL wake isolation

December 18, 2026. Guest times in UTC. **Phase 2 remains on hold.**

Three deep sleeps returned to a visible lock and the original desktop with a 2D VirtIO console and a separate VirGL device. The test process recovered rendering by replacing its EGL context. An existing accelerated Hyprland session still has no demonstrated live fallback. The signed hardware gate remains open.

[Previous gate and clean installation](../phase1-gate/README.md) · [15 image checksums](SHA256SUMS) · [Paths for this investigation](files.txt)

## Findings

The test disks were disposable overlays of the powered-off firstboot installation, updated through the local test branch to `d95ed16d1ba4989237ec9838400f557931d19c73`. QEMU 11.1.4 ran with KVM, q35, UEFI, virtual Ethernet and an EGL headless display. Captures came from the VM console. No physical sleep or Wi-Fi test ran.

| Configuration | Observed outcome |
| --- | --- |
| VirGL, 7.3.9-1-cachyos, suspend-to-idle | [Before](initial.png) → [inactive console](power1.png). The virtual RTC and Shift key did not restore access. The virtual power button woke the kernel. Hyprland and the lock survived with DPMS on, and VirtIO reported 0x1203. Display power cycling failed. |
| VirGL, same kernel, deep sleep with x-pcie-pm-no-soft-reset enabled | [Inactive](afterpm.png) after wake and [still inactive](reload.png) after Hyprland configuration reload and power-on. |
| VirGL, 6.18.68-1-cachyos-lts, suspend-to-idle with the same QEMU option | [Before](ltsbefore.png) → [stale console](ltslater.png). Mode requests and switching virtual terminals failed to restore the picture. The guest stopped responding to normal shutdown and required QEMU termination. |
| Standard VGA plus separate VirGL | [Black before sleep](fallback.png) and [black afterward](retained.png) even with the compositor restricted to VGA and software rendering. Excluded from successful wake counts. |
| 2D VirtIO plus separate VirGL on 7.3.9-1 | [Initial desktop](splitinitial.png). All three cycles below kept the same boot ID and Hyprland PID 692. Driver errors still occurred. |

| Deep sleep entry → exit | Visible password prompt | Same desktop after fixture unlock | EGL readback |
| --- | --- | --- | --- |
| 07:31:40 → 07:31:41 | [Lock 1](splitwake.png) | [Unlock 1](splitopen.png) | Retained VirGL failed. New context in the same process passed. |
| 07:34:38 → 07:34:39 | [Lock 2](splitsecond.png) | [Unlock 2](splitback.png) | Same result. |
| 07:37:46 → 07:37:47 | [Lock 3](finalsplit.png) | [Unlock 3](finalback.png) | Retained VirGL failed. Temporary llvmpipe and reinitialized VirGL both passed in one process. |

Each lock had a distinct process and exited after password entry. The display returned at 1280×800 and 74.994 Hz. The panel, dock and Prime session were active after the last unlock, hyprbars was loaded and the configuration check returned no errors. These were short guest sleeps with QEMU wake events. They do not establish prolonged sleep, wireless reconnection or hardware behavior.

## What the probe measures

The [EGL probe](../../../tests/vm/virgl-probe.c) renders two colors to an offscreen framebuffer, verifies their bytes, waits for a newline and reverses the sequence. The first two trials used a delayed signal and an earlier probe that immediately recreated VirGL. The final trial signalled the probe only after the guest returned from deep sleep. A separate llvmpipe context survived all three cycles. In all three the original VirGL context returned zero for every channel. Newly created contexts passed. The final probe deliberately exits with status 3 when recovery succeeds after a retained-context failure. A fallback or initialization error returns 1 and invalid usage returns 2.

The [guest selector](../../../tests/vm/split-virtio.sh) reads feature bit zero and maps the 2D card and accelerated render node separately. Its result matched the two environment settings applied manually in the disposable guest before login. It supplied the node to the final probe. The wrapper itself was tested with the probes. Startup through that wrapper was not tested. Neither tool changes a running compositor, restarts applications, unlocks a session or changes the installed desktop. The guest and source hashes matched for both files.

## Repeating the diagnostic

1. Use an isolated QEMU test disk with a single 2D console and an additional accelerated GPU. The tested graphics arguments were `-device virtio-vga -device virtio-gpu-gl-pci,addr=0x6 -display egl-headless,rendernode=/dev/dri/renderD128`. The test disk was at PCI slot 4 with boot index 1. A local VNC socket provided console capture. Adapt the host render path and avoid PCI slot conflicts.
2. Inside the test guest run `tests/vm/split-virtio.sh` before login. Supply the two printed assignments to the guest session for that boot only. Recheck at every boot because numbering can change. Here the console was card1 and the accelerated render node was renderD129. Confirm a usable desktop and a single active Virtual-1 output.
3. In the guest build the probe and run the two commands below in separate guest connections. Both should reach the waiting message. Use a timeout for unattended runs.

```sh
gcc -Wall -Wextra -Werror tests/vm/virgl-probe.c -o virgl-probe -lEGL -lGLESv2 -lgbm
tests/vm/split-virtio.sh ./virgl-probe virgl --hold
tests/vm/split-virtio.sh ./virgl-probe software --hold
```

4. Suspend the disposable guest. Verify QEMU reports suspended before waking it. Verify guest kernel entry and exit, a visible password field and a live lock. Send a newline to each probe through its original connection. Record the renderer names, readbacks and exit codes. Unlock through the guest console only after the lock is visible. Check the original session, windows, display and networking. Discard the test overlay to revert its environment. Keep its backing image unchanged.

## Verification and release boundary

Six [new local checks](../../../tests/check-virgl.sh) and 17 existing wake checks passed. Syntax checks covered 255 files. The 15 image hashes verified. All test VMs are off. Ignored test disks, logs, compiled probes and console fixtures remain in `tests/vm/.work/gltrial` and `tests/vm/.work/gldual`. The workstation log is in `/home/sean/Prime-Workspace.md`.

The VM profile keeps the desktop on 2D from login. A genuine live switch would require recovery in the owner of the accelerated graphics context and proof that existing application windows and the lock remain usable. The probe only owns its own context. Keep the accelerated desktop gate closed.

No tag in the foundation, deployed or main project checkout pointed to the requested revision. The firstboot candidate bundle contained only the local branch and HEAD, with SHA-256 `5bf1fce6a2c7ecde26f62e8553ccd1aaedf8696cc521abdf1c111f5c66be3e79`. The commit had no embedded signature. No other tested bundle supplied a signed tag for this revision. No signing, publication, deployment or host configuration change occurred.

After accelerated desktop recovery passes, obtain the release owner's signed managed tag and local bundle or checkout path. Verify the target and trust chain, then prove the signed upgrade from v2026.12.1 in isolation. If a runtime fix changes the release revision, the new revision needs independent verification. For supervised hardware testing, establish active Wi-Fi and verify the network test actually traverses it, inspect the lock on resume, confirm the same session, graphics and wireless route after unlock, and record rollback readiness. The other open checks from the previous gate still apply.
