/* GPL-2.0: create one exclusively owned IFB through the standard rtnetlink ABI.
 * No queue, address, route or unrelated network device operations. */
#include <sys/socket.h>
#include <sys/time.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/if_link.h>
#include <net/if.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>

struct request {struct nlmsghdr n;struct ifinfomsg i;char attrs[128];};
static struct rtattr *attr(struct request *r,int type,const void *data,size_t len)
{
 size_t at=NLMSG_ALIGN(r->n.nlmsg_len),size=RTA_LENGTH(len);
 if(at+RTA_ALIGN(size)>sizeof(*r)) {errno=EOVERFLOW;return NULL;}
 struct rtattr *a=(void *)((char *)r+at);a->rta_type=type;a->rta_len=size;
 if(len)memcpy(RTA_DATA(a),data,len);
 r->n.nlmsg_len=at+RTA_ALIGN(size);return a;
}
static int change(int create,unsigned index)
{
 struct request r;memset(&r,0,sizeof(r));r.n.nlmsg_len=NLMSG_LENGTH(sizeof(r.i));
 r.n.nlmsg_type=create?RTM_NEWLINK:RTM_DELLINK;
 r.n.nlmsg_flags=NLM_F_REQUEST|NLM_F_ACK|(create?(NLM_F_CREATE|NLM_F_EXCL):0);
 r.n.nlmsg_seq=1;r.i.ifi_family=AF_UNSPEC;r.i.ifi_index=index;
 if(create){
  if(!attr(&r,IFLA_IFNAME,"ifbsqm0",8))return -1;
  struct rtattr *nested=attr(&r,IFLA_LINKINFO,NULL,0);if(!nested)return -1;
  if(!attr(&r,IFLA_INFO_KIND,"ifb",4))return -1;
  nested->rta_len=(char *)&r+r.n.nlmsg_len-(char *)nested;
 }
 int s=socket(AF_NETLINK,SOCK_RAW,NETLINK_ROUTE);if(s<0)return -1;
 struct timeval timeout={3,0};if(setsockopt(s,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout))){close(s);return -1;}
 struct sockaddr_nl local,kernel;memset(&local,0,sizeof(local));memset(&kernel,0,sizeof(kernel));local.nl_family=kernel.nl_family=AF_NETLINK;
 if(bind(s,(void *)&local,sizeof(local)) || sendto(s,&r,r.n.nlmsg_len,0,(void *)&kernel,sizeof(kernel))!=(ssize_t)r.n.nlmsg_len){close(s);return -1;}
 char buf[4096];struct sockaddr_nl from;socklen_t flen=sizeof(from);int len=recvfrom(s,buf,sizeof(buf),0,(void *)&from,&flen);int result=-1;
 if(len>=0 && from.nl_pid==0){
  for(struct nlmsghdr *n=(void *)buf;NLMSG_OK(n,len);n=NLMSG_NEXT(n,len)){
   if(n->nlmsg_seq!=1 || n->nlmsg_type!=NLMSG_ERROR)continue;
   if(n->nlmsg_len<NLMSG_LENGTH(sizeof(struct nlmsgerr))){errno=EPROTO;break;}
   struct nlmsgerr *e=NLMSG_DATA(n);if(e->error){errno=-e->error;break;}result=0;break;
  }
 }
 close(s);return result;
}
int main(int argc,char **argv)
{
 if(argc==2 && !strcmp(argv[1],"create")){
  if(if_nametoindex("ifbsqm0")){fputs("IFB name already exists\n",stderr);return 1;}
  if(change(1,0)){perror("IFB create");return 1;}return 0;
 }
 if(argc==3 && !strcmp(argv[1],"delete")){
  char *end;errno=0;unsigned long n=strtoul(argv[2],&end,10);
  if(errno || !*argv[2] || *end || !n || n>INT32_MAX || if_nametoindex("ifbsqm0")!=n){fputs("IFB identity mismatch\n",stderr);return 1;}
  if(change(0,n)){perror("IFB delete");return 1;}return 0;
 }
 fputs("Usage: hg633-ifb create | delete EXPECTED_IFINDEX\n",stderr);return 2;
}
