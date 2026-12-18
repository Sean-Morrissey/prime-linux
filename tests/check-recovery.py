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
