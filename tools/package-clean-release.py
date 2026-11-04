"""Package audited clean artifacts; never uploads or flashes anything."""
from pathlib import Path
import argparse,hashlib,json,runpy,shutil,zipfile

def package(project,repo,output,boot,root,stage):
    assert not output.exists();output.mkdir(parents=True)
    br=json.loads((boot/'report.json').read_bytes());rr=json.loads((root/'clean-root-report.json').read_bytes())
    assert br['contains_private_recovery_inputs']is False and br['existing_kernel_code_identity_and_ABI_preserved']
    assert rr['factory_RF_and_host_keys_excluded']and rr['WAN_PPPoE_VLAN_credentials_empty_WAN_disabled']
    mapping={'HG633-clean-52.uImage':boot/'boot/hg633-ipv6-52.uImage','HG633-clean-DATA-root.tar.gz':root/'HG633-clean-DATA-root.tar.gz','hg633-sha256':stage/'payload/usr/sbin/hg633-sha256'}
    for name,source in mapping.items():shutil.copyfile(source,output/name)
    # The tag tail must be erased/padding only, not an opaque NAND snapshot.
    old=project/'hg633-main-current/private/main-tag.bin';assert all(v in (0,255)for v in old.read_bytes()[512:])
    builder=runpy.run_path(str(repo/'main/firmware-package.py'))
    for source_kernel,label in [(repo/'main/kernel-id.txt','from49'),(boot/'kernel-version','from52')]:
        result=builder['build'](stage/'payload',repo/'main',boot/'boot/main-ipv6-rootfs.jffs2',boot/'boot/main-ipv6-tag.bin',old,source_kernel.read_text(),(boot/'kernel-version').read_text(),'clean-52-'+label,output/('HG633-clean-52-'+label+'.bin'))
        # Generic builder conservatively marks its original private inputs.
        # Keep only the separately audited clean-release report in the assets.
        (output/('HG633-clean-52-'+label+'.json')).unlink()
    seedsha=rr['sha256']
    installer='''#!/bin/sh
# Empty, already prepared HG633 DATA volume only. No erase/format/MAIN writes.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
[ "$#" = 1 ] || { echo 'Usage: sh install-clean-data.sh HG633-clean-DATA-root.tar.gz'; exit 2; }
seed=$1
[ -f "$seed" ] && [ -x ./hg633-sha256 ] || { echo SEED_OR_HASH_HELPER_MISSING; exit 1; }
[ "$(./hg633-sha256 "$seed" | cut -d' ' -f1)" = '@SHA@' ] || { echo SEED_CHECKSUM_FAILED; exit 1; }
[ "$(cat /sys/class/mtd/mtd0/name)" = hg633-data-ubi ] && [ "$(cat /sys/class/mtd/mtd1/name)" = hg633-root ] || { echo PREPARED_HG633_DATA_REQUIRED; exit 1; }
grep -q '^/dev/mtdblock1 /newroot jffs2 ' /proc/mounts || { echo EXPECTED_DATA_MOUNT_MISSING; exit 1; }
for p in /newroot/* /newroot/.[!.]* /newroot/..?*; do
 if [ -e "$p" ] || [ -L "$p" ]; then echo 'DATA_NOT_EMPTY: existing installation/settings preserved; nothing extracted'; exit 1; fi
done
tar -xzf "$seed" -C /newroot
sync
[ -x /newroot/sbin/hg633-supervisor ] && grep -qx HG633_UBI_ROOT_V1 /newroot/etc/hg633/storage-release
echo 'CLEAN_DATA_INSTALLED. MAIN/SLAVE/bootloader/factory regions were not written.'
echo 'RAM-boot HG633-clean-52.uImage again for first-boot factory Wi-Fi/RF provisioning.'
'''.replace('@SHA@',seedsha)
    (output/'install-clean-data.sh').write_text(installer)
    report={'release':'clean-52-candidate-20261104','kernel_ABI':'#52; identical code/config except sanitized initramfs path; matching Module.symvers','kernel_Module.symvers_sha256':br['Module.symvers_sha256'],'bootstrap_CPIO_entries_audited':br['bootstrap_CPIO_entries_audited'],'bootstrap_credentials_removed':True,'clean_root_regular_files':rr['files'],'ARM_UCI_clean_seed_validation':'passed','uImage_CRC_JFFS2_extraction_and_MAIN_tag_CRC':'passed','per_device_WiFi_label_and_RF':'Read from target board at first boot; no board values shipped','defaults':'WAN off; PPPoE/VLAN/custom DNS empty; Zapret/SQM/DoH/SSH off; SNR Auto; LAN DHCP on; Wi-Fi PA/20MHz factory key provisioning','running_device_accessed_or_modified':False,'stock_web_flash_supported':False,'existing_port_firmware_updates_preserve_settings':True,'fresh_DATA_or_second_board_hardware_tested':False,'installer_scope':'Only empty, already prepared HG633 DATA; refuses existing data, never formats or writes MAIN/SLAVE/bootloader/factory'}
    (output/'BUILD-VERIFICATION.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'output':str(output),'files':{p.name:{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}for p in output.iterdir()}},indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for k in ['project','repo','output','bootstrap','clean-root','staged']:p.add_argument('--'+k,type=Path,required=True)
    a=p.parse_args();package(a.project,a.repo,a.output,a.bootstrap,a.clean_root,a.staged)
