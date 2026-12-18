#!/usr/bin/env python3
"""Exercise the layout parser without devices, mounts or privileges."""
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock, patch
import json

recovery = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'layer/system/updates/prime-recovery'))
uuid = '12345678-1234-1234-1234-123456789abc'
new = '@prime-abcdef012345'
fstab = f"""# test
UUID={uuid} / btrfs rw,subvol=/@ 0 0
UUID={uuid} /home btrfs rw,subvol=/@home 0 0
UUID=1234-ABCD /boot vfat rw 0 2
"""
entry = f"""title Test
linux /vmlinuz
initrd /initramfs.img
options root=UUID={uuid} rootflags=subvol=@ rw
"""
shared = {'/root': '@root', '/srv': '@srv', '/var/cache': '@cache',
          '/var/tmp': '@tmp', '/var/log': '@log'}
extra = ''.join(f'UUID={uuid} {p} btrfs subvol=/{name},defaults,noatime,compress=zstd:1 0 0\n'
                for p, name in shared.items())
extra += ('tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0\n'
          '/dev/nvme0n1p4 /mnt/windows ntfs3 rw,uid=1000,gid=1000,nofail 0 0\n')
observed = {p: f'btrfs {uuid} /{name}' for p, name in shared.items()}
observed.update({'/tmp': 'tmpfs tmpfs /', '/mnt/windows': 'ntfs3 /dev/nvme0n1p4 /'})


class Recovery(unittest.TestCase):
    def run_plan(self, mounts=fstab, boot=entry):
        return recovery['rewrite'](mounts, boot, uuid, '@', new)

    def test_separate_store(self):
        mounts, boot = self.run_plan()
        self.assertIn('subvol=/' + new + '-store', mounts)
        self.assertIn('subvol=/' + new + '\t0', mounts)
        self.assertIn('subvol=/@home', mounts)
        self.assertIn('rootflags=subvol=' + new + ' rw', boot)

    def test_repeated_recovery(self):
        mounts, boot = self.run_plan()
        next_root = '@prime-123456abcdef'
        mounts, boot = recovery['rewrite'](mounts, boot, uuid, new, next_root)
        self.assertEqual(mounts.count('/.snapshots'), 1)
        self.assertNotIn(new, mounts + boot)

    def test_no_home(self):
        with self.assertRaises(ValueError):
            self.run_plan('\n'.join(x for x in fstab.splitlines() if '/home' not in x))

    def test_ambiguous_root(self):
        with self.assertRaises(ValueError):
            self.run_plan(fstab.replace('rw,', 'subvolid=256,'))

    def test_wrong_uuid(self):
        with self.assertRaises(ValueError):
            self.run_plan(boot=entry.replace(uuid, 'other'))

    def test_multiple_options(self):
        with self.assertRaises(ValueError):
            self.run_plan(boot=entry + 'options ro\n')

    def test_unknown_store(self):
        with self.assertRaises(ValueError):
            self.run_plan(fstab + 'UUID=X /.snapshots btrfs defaults 0 0\n')

    def test_other_submount(self):
        with self.assertRaises(ValueError):
            self.run_plan(fstab + 'UUID=X /var btrfs defaults 0 0\n')

    def test_shared_mounts_survive_two_trials(self):
        command = Mock(side_effect=lambda *args: observed[args[-1]])
        with patch.dict(recovery['rewrite'].__globals__, run=command):
            mounts, boot = self.run_plan(fstab + extra)
            self.assertIn(extra, mounts)
            mounts, boot = recovery['rewrite'](mounts, boot, uuid, new, '@prime-123456abcdef')
            self.assertIn(extra, mounts)
            self.assertEqual(command.call_count, 2 * len(observed))
            self.assertEqual(mounts.count('/.snapshots'), 1)

    def test_unrecognized_shared_mounts(self):
        for before, after in (
                (uuid, 'other'), ('@root', '@home'), ('/srv ', '/var/lib '),
                ('/var/cache ', '/var/lib/pacman '), ('defaults,', 'bind,'),
                ('defaults,', 'defaults,subvolid=9,'), ('btrfs', 'overlay'),
                ('mode=1777', 'mode=0777'), ('/dev/nvme0n1p4', '/dev/sda'),
                ('ntfs3', 'vfat'), ('nofail', 'auto'), ('uid=1000', 'uid=0'),
                ('/mnt/windows', '/boot'), ('/var/tmp ', '/var/cache ')):
            with self.subTest(after=after), patch.dict(
                    recovery['rewrite'].__globals__, run=lambda *args: observed[args[-1]]):
                with self.assertRaises(ValueError):
                    self.run_plan(fstab + extra.replace(before, after, 1))

    def test_live_mount_drift(self):
        for path in observed:
            for bad in ('', observed[path] + '\n' + observed[path], 'tmpfs tmpfs /wrong'):
                actual = dict(observed)
                actual[path] = bad
                with self.subTest(path=path, value=bad), patch.dict(
                        recovery['rewrite'].__globals__, run=lambda *args: actual[args[-1]]):
                    with self.assertRaises(ValueError):
                        self.run_plan(fstab + extra)

    def test_separate_package_or_recovery_state(self):
        for path in ('/var/lib/pacman', str(recovery['STATE'])):
            with self.subTest(path=path), patch.dict(
                    recovery['root_uuid'].__globals__, run=lambda *args: path if args[-1] == path else '/'):
                with self.assertRaises(ValueError):
                    recovery['root_uuid']()

    def test_new_boot_digest_required(self):
        finish = recovery['finish']
        mark = Mock()
        mark.read_text.return_value = json.dumps([new, 'linux.conf', 'menu', 'a' * 64])
        with patch.dict(finish.__globals__, MARK=mark, selected=Mock()) as scope:
            with self.assertRaises(ValueError):
                finish('keep', 'b' * 64)
            scope['selected'].assert_not_called()
            mark.unlink.assert_not_called()

    def test_unknown_directive(self):
        with self.assertRaises(ValueError):
            self.run_plan(boot=entry + 'efi /boot.efi\n')


if __name__ == '__main__':
    unittest.main()
