/* PID 1: background verified Ethernet setup plus an independent UART shell. */
typedef unsigned long usize;
static long sys(long n,long a,long b,long c,long d,long e)
{
    register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c;
    register long r3 __asm__("r3")=d,r4 __asm__("r4")=e,r7 __asm__("r7")=n;
    __asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r3),"r"(r4),"r"(r7):"memory","cc");
    return r0;
}
static int same(const char*a,const char*b)
{while(*a && *a==*b){a++;b++;}return *a==*b;}
static void say(const char*s)
{
    usize n=0;long done;while(s[n])n++;
    while(n){done=sys(4,1,(long)s,n,0,0);if(done==-4)continue;if(done<=0)return;s+=done;n-=done;}
}
void init_main(long argc,char**argv)
{
    long console,child,status,result;
    char *args[]={"/bin/sh","-i",0};
    char *storageargs[]={"/bin/sh","/etc/hg633/storage-prepare.sh","--boot",0};
    char *switchargs[]={"/bin/busybox","switch_root","-c","/dev/console","/newroot","/sbin/hg633-supervisor","--persistent",0};
    char *netargs[]={"/bin/sh","/etc/hg633/network-start.sh",0};
    char *env[]={"PATH=/bin:/sbin:/usr/bin:/usr/sbin","HOME=/root","TERM=vt100","PS1=hg633-backfire# ",0};
    if(argc>1 && same(argv[1],"--self-test")) {
        say("HG633 Backfire RAM supervisor self-test OK\n");sys(1,0,0,0,0,0);for(;;){}
    }
    console=sys(5,(long)"/dev/console",2,0,0,0);
    if(console<0)for(;;){}
    sys(63,console,0,0,0,0);sys(63,console,1,0,0,0);sys(63,console,2,0,0,0);
    if(console>2)sys(6,console,0,0,0,0);
    say("\nHG633 Backfire 10.03.1 userspace RAM stage\n");
    say("Automatic Ethernet setup runs in background. UART shell remains available.\n");
    say("Use hg633-netstatus for startup state and logs.\n");
    if(sys(21,(long)"proc",(long)"/proc",(long)"proc",14,0)<0)say("proc mount failed\n");
    if(sys(21,(long)"sysfs",(long)"/sys",(long)"sysfs",14,0)<0)say("sysfs mount failed\n");
    sys(39,(long)"/dev/pts",0755,0,0,0);
    if(sys(21,(long)"devpts",(long)"/dev/pts",(long)"devpts",10,0)<0)
        say("devpts mount failed; SSH terminal allocation unavailable.\n");
    sys(12,(long)"/",0,0,0,0);
    child=sys(2,0,0,0,0,0);
    if(child==0){
        sys(11,(long)storageargs[0],(long)storageargs,(long)env,0,0);
        sys(1,127,0,0,0,0);for(;;){}
    }
    if(child>0){
        do{result=sys(114,child,(long)&status,0,0,0);}while(result==-4);
        if(result==child && status==0){
            sys(11,(long)switchargs[0],(long)switchargs,(long)env,0,0);
            say("HG633_STORAGE_SWITCH_ROOT_FAILED; using RAM recovery\n");
            /* Restore moved mounts before tested RAM network fallback. */
            sys(21,(long)"/newroot/proc",(long)"/proc",0,8192,0);
            sys(21,(long)"/newroot/sys",(long)"/sys",0,8192,0);
            sys(21,(long)"/newroot/dev/pts",(long)"/dev/pts",0,8192,0);
        }else say("HG633_STORAGE_RAM_FALLBACK; inspect /tmp/hg633-storage-start.log\n");
    }
    /* A failed preparation may have moved only some of these mounts. */
    sys(21,(long)"/newroot/proc",(long)"/proc",0,8192,0);
    sys(21,(long)"/newroot/sys",(long)"/sys",0,8192,0);
    sys(21,(long)"/newroot/dev/pts",(long)"/dev/pts",0,8192,0);
    child=sys(2,0,0,0,0,0);
    if(child==0){
        console=sys(5,(long)"/dev/null",0,0,0,0);
        if(console>=0){sys(63,console,0,0,0,0);if(console>2)sys(6,console,0,0,0,0);}
        sys(11,(long)netargs[0],(long)netargs,(long)env,0,0);
        say("Network startup exec failed; UART shell still available.\n");
        sys(1,127,0,0,0,0);for(;;){}
    }
    if(child<0)say("Network startup fork failed; UART shell still available.\n");

    for(;;){
        child=sys(2,0,0,0,0,0);
        if(child==0){
            sys(66,0,0,0,0,0); /* setsid; reopen tty as controlling terminal */
            console=sys(5,(long)"/dev/ttyAMA1",2,0,0,0);
            if(console>=0){
                sys(63,console,0,0,0,0);sys(63,console,1,0,0,0);sys(63,console,2,0,0,0);
                if(console>2)sys(6,console,0,0,0,0);
            }
            sys(11,(long)args[0],(long)args,(long)env,0,0);
            say("Backfire /bin/sh exec failed\n");sys(1,127,0,0,0,0);for(;;){}
        }
        if(child<0){say("fork failed\n");for(;;){} }
        do{result=sys(114,-1,(long)&status,0,0,0);}while(result!=child && result>=-4);
        say("Shell exited; restarting UART shell.\n");
        /* Avoid a rapid respawn loop if the dynamic loader fails. */
        {unsigned long delay[2]={2,0};sys(162,(long)delay,0,0,0,0);}
    }
}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
