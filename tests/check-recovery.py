#!/usr/bin/env python3
"""Exercise the layout parser without devices, mounts or privileges."""
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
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


class ImageTrial(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.boot = self.base / 'boot'
        self.archive = self.base / 'archive'
        self.modules = self.base / 'modules'
        self.firmware = self.base / 'firmware'
        self.snap = self.base / '7/snapshot'
        self.entry = self.boot / 'main.conf'
        self.identifier = self.base / 'boot-id'
        for directory in (self.boot, self.archive, self.firmware, self.modules / 'new',
                          self.snap / 'usr/lib/modules/old'):
            directory.mkdir(parents=True)
        self.identifier.write_text('after')
        self.config = entry.replace('vmlinuz', 'vmlinuz-linux').replace(
            'initramfs.img', 'intel-ucode.img\ninitrd /initramfs-linux.img')
        self.entry.write_text(self.config)
        self.command = Mock(side_effect=self.run_command)
        scope = patch.dict(recovery['archived'].__globals__, STATE=self.base, ENTRIES=self.boot,
                           ARCHIVE=self.archive, BOOT=self.boot, BOOT_ID=self.identifier,
                           FIRMWARE=self.firmware, MODULES=self.modules, run=self.command)
        scope.start()
        self.addCleanup(scope.stop)
        uname = patch('os.uname', return_value=Mock(release='new'))
        uname.start()
        self.addCleanup(uname.stop)
        (self.snap / 'usr/lib/modules/old/vmlinuz').write_text('old')
        (self.modules / 'new/vmlinuz').write_text('new')
        self.images = recovery['images'](self.config)
        for i, image in enumerate(self.images):
            image.write_text('new')
            (self.archive / str(i)).write_text('old')
        sha = recovery['sha']
        self.manifest = self.archive / 'manifest'
        self.manifest.write_text(json.dumps(dict(snapshot='7', release='old', boot='before',
            entry='main.conf', config=sha(self.entry), policy={'mode': 'disabled'},
            hashes=[sha(self.archive / str(i)) for i in range(3)])))
        self.receipt = self.base / 'snapshot-images'
        self.receipt.write_text('7 ' + sha(self.manifest) + ' current')

    def run_command(self, *args):
        if args[:2] == ('bootctl', 'status'):
            return 'Secure Boot: disabled (unsupported)'
        if args[0] == 'lsinitcpio':
            return f'usr/lib/modules/{args[-1].read_text()}/driver.ko.zst'
        if args[0] == 'findmnt':
            return '1234-ABCD'
        self.fail(args)

    def trial(self):
        return recovery['archived'](self.snap, new, self.config, 'main.conf', 'current')

    def test_private_kernel_and_ordered_initrds(self):
        config, files, hashes = self.trial()
        self.assertIn(f'linux /{new[1:]}/0\ninitrd /{new[1:]}/1\ninitrd /{new[1:]}/2\n', config)
        target = self.boot / new[1:]
        target.mkdir()
        recovery['copy_images'](files, target, hashes)
        self.assertTrue(all(p.read_text() == 'new' for p in self.images))
        self.assertEqual([recovery['sha'](target / str(i)) for i in range(3)], hashes)

    def test_tampering_after_validation(self):
        _, files, hashes = self.trial()
        files[0].write_text('corrupt')
        target = self.boot / new[1:]
        target.mkdir()
        with self.assertRaises(ValueError):
            recovery['copy_images'](files, target, hashes)
        self.assertFalse(list(target.iterdir()))

    def test_changed_assets_fail_closed(self):
        for path in [self.entry, self.manifest, self.receipt, self.archive / '0',
                     self.archive / '1', self.archive / '2', self.modules / 'new/vmlinuz',
                     self.snap / 'usr/lib/modules/old/vmlinuz', self.images[-1]]:
            original = path.read_bytes()
            with self.subTest(path=path), self.assertRaises(ValueError):
                path.write_text('corrupt')
                self.trial()
            path.write_bytes(original)

    def test_requires_verified_return_boot(self):
        self.identifier.write_text('before')
        with self.assertRaises(ValueError):
            self.trial()

    def test_foreign_snapshot_and_current_digest(self):
        text = self.receipt.read_text()
        for bad in ['8' + text[1:], text.replace('current', 'unknown')]:
            self.receipt.write_text(bad)
            with self.assertRaises(ValueError):
                self.trial()

    def test_no_loader_redirects(self):
        for bad in ['../../other', 'unknown.img', 'intel-ucode.img /other.img']:
            with self.assertRaises(ValueError):
                recovery['images'](self.config.replace('intel-ucode.img', bad))
        with self.assertRaises(ValueError):
            recovery['images'](self.config.replace(' rw', ' rw initrd=other'))

    def test_insufficient_free_space(self):
        with patch('shutil.disk_usage', return_value=Mock(free=128 * 1024**2)):
            with self.assertRaises(ValueError):
                self.trial()

    def test_boot_mount_readonly_preserves_other_mounts(self):
        result = recovery['readonly_boot'](fstab)
        self.assertEqual(result, fstab.replace('UUID=1234-ABCD /boot vfat rw 0 2',
                                              'UUID=1234-ABCD\t/boot\tvfat\tro\t0\t2'))
        with self.assertRaises(ValueError):
            recovery['readonly_boot'](fstab.replace('1234-ABCD', 'other'))

    def test_firmware_state_changed(self):
        (self.firmware / 'db-abc').write_text('replaced')
        with self.assertRaises(ValueError):
            self.trial()

    def test_enabled_secure_boot_binds_policy_and_rejects_setup_mode(self):
        self.command.side_effect = lambda *args: 'Secure Boot: enabled (user)'
        with self.assertRaises(ValueError):
            recovery['boot_policy']()
        for key in ('db', 'PK', 'KEK', 'SetupMode', 'SecureBoot'):
            (self.firmware / (key + '-abc')).write_bytes(b'abcd' + bytes([int(key == 'SecureBoot')]))
        baseline = recovery['boot_policy']()
        self.assertEqual(baseline['mode'], 'enabled')
        (self.firmware / 'dbx-abc').write_text('new revocation')
        self.assertNotEqual(baseline, recovery['boot_policy']())
        (self.firmware / 'SetupMode-abc').write_bytes(b'abcd\x01')
        with self.assertRaises(ValueError):
            recovery['boot_policy']()

    def test_no_ambiguous_firmware_mode(self):
        for output in ('', 'Secure Boot: unknown', 'Secure Boot: enabled\nSecure Boot: disabled'):
            self.command.side_effect = lambda *args: output
            with self.assertRaises(ValueError):
                recovery['boot_policy']()


class Keep(unittest.TestCase):
    original = 'linux.conf'
    trial = new[1:] + '.conf'
    digest = 'a' * 64

    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.entries = self.base / 'entries'
        self.entries.mkdir()
        self.modules = self.base / 'modules'
        (self.modules / 'main').mkdir(parents=True)
        (self.modules / 'main/vmlinuz').touch()
        self.mark = self.base / 'recovery-trial'
        self.record = [new, self.original, entry, self.digest]
        self.mark.write_text(json.dumps(self.record + [True]))
        self.inventory = [{'id': 'auto-reboot-to-firmware-setup', 'type': 'auto'}]
        self.add_entry(self.original)
        self.command = Mock(side_effect=self.run_command)
        scope = patch.dict(recovery['finish'].__globals__, ENTRIES=self.entries,
                           MODULES=self.modules, MARK=self.mark, STATE=self.base,
                           run=self.command, selected=lambda: {'id': self.trial})
        scope.start()
        self.addCleanup(scope.stop)

    def run_command(self, *args):
        if args == ('bootctl', 'list', '--json=short'):
            return json.dumps(self.inventory)
        if args == ('findmnt', '-no', 'FSROOT', '-M', '/'):
            return '/' + new
        self.fail(f'Unexpected command {args}')

    def add_entry(self, name):
        self.inventory.append({'id': name, 'type': 'type1'})
        (self.entries / name).write_text(entry)

    def test_single_kernel_with_firmware_menu(self):
        self.assertTrue(recovery['can_keep'](self.original))
        self.add_entry(self.trial)
        self.assertTrue(recovery['can_keep'](self.original, self.trial))

    def test_second_kernel_even_without_an_entry(self):
        (self.modules / 'lts').mkdir()
        (self.modules / 'lts/vmlinuz').touch()
        self.assertFalse(recovery['can_keep'](self.original))

    def test_unlisted_menu_file_and_unified_image(self):
        hidden = self.entries / 'alternate.CONF'
        hidden.touch()
        self.assertFalse(recovery['can_keep'](self.original))
        hidden.unlink()
        self.inventory.append({'id': 'alternate.efi', 'type': 'type2'})
        self.assertFalse(recovery['can_keep'](self.original))

    def test_missing_inventory_blocks_keep(self):
        self.command.side_effect = OSError()
        self.assertFalse(recovery['can_keep'](self.original))

    def test_drift_refuses_before_baseline_or_default_change(self):
        self.add_entry(self.trial)
        self.add_entry('lts.conf')
        with self.assertRaises(ValueError):
            recovery['finish']('keep', self.digest)
        self.assertTrue(self.mark.exists())
        self.assertTrue((self.entries / self.trial).exists())

    def test_prior_receipt_can_always_return_after_a_trial(self):
        self.add_entry(self.trial)
        self.add_entry('lts.conf')
        selected = {'id': self.original, 'isDefault': True}
        for flag in ([], [False]):
            with self.subTest(flag=flag), patch.dict(
                    recovery['finish'].__globals__, selected=lambda: selected), \
                    patch.object(Path, 'glob', return_value=iter(())), patch('os.sync'):
                self.mark.write_text(json.dumps(self.record + flag))
                (self.entries / self.trial).write_text(entry)
                recovery['finish']('cancel', self.digest)
                self.assertFalse(self.mark.exists())
                self.assertFalse((self.entries / self.trial).exists())
                self.assertTrue((self.entries / 'lts.conf').exists())

    def cancel_archived(self):
        selected = {'id': self.original, 'isDefault': True}
        def mounted(*args):
            return 'vfat' if 'FSTYPE' in args else '/boot'
        with patch.dict(recovery['finish'].__globals__, selected=lambda: selected,
                        BOOT=self.base, run=mounted), patch.object(Path, 'glob', return_value=iter(())), \
                patch('os.sync'):
            recovery['finish']('cancel', self.digest)

    def archived_files(self):
        self.add_entry(self.trial)
        folder = self.base / new[1:]
        folder.mkdir()
        files = [folder / str(i) for i in range(2)]
        for p in files:
            p.write_text('old')
        self.mark.write_text(json.dumps(self.record + [False, [recovery['sha'](p) for p in files]]))
        return files

    def test_cannot_keep_archived_images_even_with_single_kernel(self):
        self.archived_files()
        with self.assertRaises(ValueError):
            recovery['finish']('keep', self.digest)
        self.assertTrue(self.mark.exists())

    def test_cleanup_refuses_unexpected_or_modified_files(self):
        first, second = self.archived_files()
        foreign = first.parent / 'foreign'
        foreign.write_text('other')
        with self.assertRaises(ValueError):
            self.cancel_archived()
        self.assertTrue(foreign.exists())
        foreign.unlink()
        second.write_text('modified')
        with self.assertRaises(ValueError):
            self.cancel_archived()
        self.assertTrue(first.exists() and self.mark.exists() and (self.entries / self.trial).exists())

    def test_retry_interrupted_cleanup(self):
        first, second = self.archived_files()
        (self.entries / self.trial).unlink()
        first.unlink()
        self.cancel_archived()
        self.assertFalse(second.parent.exists() or self.mark.exists())
        self.assertTrue((self.entries / self.original).exists())

    def test_interrupted_copy_accepts_only_unpublished_verified_prefix(self):
        first, second = self.archived_files()
        archive = self.base / 'archive'
        archive.mkdir()
        source = archive / first.name
        source.write_text('old')
        with patch.dict(recovery['finish'].__globals__, ARCHIVE=archive):
            first.write_text('ol')
            with self.assertRaises(ValueError):
                self.cancel_archived()  # The loader already exists.
            (self.entries / self.trial).unlink()
            first.write_text('xx')
            with self.assertRaises(ValueError):
                self.cancel_archived()
            first.write_text('ol')
            source.write_text('ole')
            with self.assertRaises(ValueError):
                self.cancel_archived()
            source.write_text('old')
            self.cancel_archived()
        self.assertFalse(second.parent.exists() or self.mark.exists())

    def test_interrupted_copy_empty_file(self):
        first, second = self.archived_files()
        archive = self.base / 'archive'
        archive.mkdir()
        (archive / first.name).write_text('old')
        first.write_bytes(b'')
        second.unlink()
        (self.entries / self.trial).unlink()
        with patch.dict(recovery['finish'].__globals__, ARCHIVE=archive):
            self.cancel_archived()
        self.assertFalse(first.parent.exists() or self.mark.exists())


if __name__ == '__main__':
    unittest.main()
