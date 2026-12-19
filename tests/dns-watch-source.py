# Diagnostic staging of the DNS watch: the hook counts each stage, the reader tells them apart, lookups are "Looked up" (not Allowed), process-only identity stays a process.
import re,sys
R=lambda p:open(p).read()
hook,dns,watch,act,log=R('Companions/MBXDNSHook/Tweak.xm'),R('NetGuard/MBXDNS.m'),R('Shared/MBXDNSWatch.h'),R('Preferences/MBXActivityController.m'),R('Shared/MBXActivityLog.h')
bad=0
def need(c,m):
    global bad
    if not c:print('FAIL:',m);bad+=1
need(all(f'Bump({i})' in hook for i in range(5)),'hook counts messages, lookups, accepted, rejected and failed writes')
need('notify_set_state' in hook and 'notify_get_state' in dns,'counters travel by Darwin notification state, not only by file')
need('"getaddrinfo"' in hook and '"params"' in hook and '"hostname"' in hook,'expected message fixture: command=getaddrinfo, params{hostname}')
need('@"l":@([old[@"l"] integerValue]+1)' in dns and 'entry[@"a"]=@([entry[@"a"]' not in dns,'a passive lookup is counted as looked up, never as allowed')
need('Process: ' in dns,'a process-only identity is shown as a process')
need('looked-up' in act and 'matches a block rule' not in act and 'no block rule matches' not in act and '@"Looked up"' not in act,'Activity shows looked-up names as plain Allowed rows, with no rule-match jargon')
need('@"l"' in log,'activity store carries the lookup count')
need('MBXDNSPoll(' in R('NetGuard/main.m'),'Net Guard actually runs the DNS watch reader on a timer')
import subprocess
r=subprocess.run('gcc -Wall -o /tmp/dnswire_t tests/dnswire.c && /tmp/dnswire_t',shell=True,capture_output=True,text=True)
need(r.returncode==0 and 'ok' in r.stdout,'wire format round trip (out of order, too long, missing frame)')
need('WireSend(pid,host)' in hook and 'MBXDNSWireDecode' in dns,'lookups travel as notification frames, not a file the sandbox refuses')
need('ResponsiblePid(' in dns and 'responsibility_get_pid_responsible_for_pid' in dns,'helper lookups are attributed to the responsible app')
print('FAILED' if bad else 'ok');sys.exit(1 if bad else 0)
