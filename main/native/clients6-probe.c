/* One link-local ICMPv6 echo to the fixed LAN bridge; no scanning or waiting. */
#include <sys/socket.h>
#include <sys/time.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/icmp6.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <string.h>
int main(int argc,char **argv) {
 unsigned index=if_nametoindex("br-lan");int s,hops=1,loop=0;struct sockaddr_in6 peer;struct icmp6_hdr echo;struct timeval wait={1,0};
 if(!index)return 1;
 s=socket(AF_INET6,SOCK_RAW,IPPROTO_ICMPV6);if(s<0)return 1;
 if(setsockopt(s,IPPROTO_IPV6,IPV6_MULTICAST_IF,&index,sizeof(index)) || setsockopt(s,IPPROTO_IPV6,IPV6_MULTICAST_HOPS,&hops,sizeof(hops)) || setsockopt(s,IPPROTO_IPV6,IPV6_MULTICAST_LOOP,&loop,sizeof(loop)) || setsockopt(s,SOL_SOCKET,SO_SNDTIMEO,&wait,sizeof(wait))){close(s);return 1;}
 memset(&peer,0,sizeof(peer));peer.sin6_family=AF_INET6;peer.sin6_scope_id=index;
 if(inet_pton(AF_INET6,"ff02::1",&peer.sin6_addr)!=1){close(s);return 1;}
 memset(&echo,0,sizeof(echo));echo.icmp6_type=ICMP6_ECHO_REQUEST;echo.icmp6_id=htons((unsigned)getpid());
 int ok=sendto(s,&echo,sizeof(echo),0,(struct sockaddr*)&peer,sizeof(peer))==sizeof(echo);
 /* Refresh only previously observed link-local peers; never invent an IPv6
  * address from a MAC or send probes through a WAN/default route. */
 for(int i=1;i<argc && i<=64;i++){
  if(inet_pton(AF_INET6,argv[i],&peer.sin6_addr)!=1 || !IN6_IS_ADDR_LINKLOCAL(&peer.sin6_addr))continue;
  if(sendto(s,&echo,sizeof(echo),0,(struct sockaddr*)&peer,sizeof(peer))==sizeof(echo))ok=1;
 }
 close(s);return ok?0:1;
}
