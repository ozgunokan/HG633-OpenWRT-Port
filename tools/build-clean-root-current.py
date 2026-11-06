"""Current clean #52 seed: SSH on with empty-root support; WAN services off.
Keeps the historical release builder immutable and requires reviewed native inputs.
"""
from pathlib import Path
import argparse,importlib.util,json
def build(base,payload,repo,catalog,kernel,output):
    assert (payload/'usr/sbin/hg633-dropbear').is_file(),'Build the reviewed empty-password/PTY SSH helper first'
    assert (payload/'usr/sbin/hg633-clients6-probe').is_file(),'Build the LAN-only IPv6 probe first'
    spec=importlib.util.spec_from_file_location('hg633_clean_historical',repo/'tools/build-clean-root.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
    original=m.clean_configs
    def configs(source):
        result=original(source)
        result['etc/hg633/admin-config/ssh']=m.uci('ssh','main',dict(enabled='1',interface='both',port='22',password_auth='1',root_login='1',forwarding='0',keepalive='0',idle='0'))
        return result
    m.clean_configs=configs
    target=m.build(base,payload,repo,catalog,kernel,output)
    report=output/'clean-root-report.json';data=json.loads(report.read_bytes());data.update(SSH_enabled_on_LAN_and_recovery=True,empty_root_SSH_and_PTY_helper_required=True,root_password_notice=True,LAN_linklocal_without_ISP_IPv6=True)
    report.write_text(json.dumps(data,indent=2)+'\n');return target
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['base','payload','repo','catalog','kernel','output']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();build(a.base,a.payload,a.repo,a.catalog,a.kernel,a.output)
