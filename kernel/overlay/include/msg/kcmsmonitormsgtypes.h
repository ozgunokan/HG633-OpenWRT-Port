/* Recovered subset of CMS message constants from the actual 2022 NAND kernel.
 * Not a recovered original SDK header. Missing constants are deliberately undefined.
 * See recovered-message-values.json for instruction addresses and evidence.
 */
#ifndef HG633_RECOVERED_CMS_VALUES_H
#define HG633_RECOVERED_CMS_VALUES_H

#define ATP_MSG_MONITOR_EVT_COREDUMP_FINISH 0xa52eU
#define ATP_MSG_MONITOR_EVT_USBSTORAGE_PLUGIN 0xa518U
#define ATP_MSG_MONITOR_EVT_USBSTORAGE_PLUGOUT 0xa519U
#define ATP_MSG_MONITOR_EVT_RCV_PADT 0xa526U
#define ATP_MSG_MONITOR_EVT_DATACARD_START 0xa508U
#define ATP_MSG_MONITOR_EVT_DATACARD_STOP 0xa509U
#define ATP_MSG_MONITOR_EVT_IPP_START 0xa515U
#define ATP_MSG_MONITOR_EVT_IPP_STOP 0xa516U


/* Recovered from actual stock ARM call sites, not newly assigned values:
 * ip_rcv c023a0bc/c023a0c4: warning=0x10, firewall=0x400000.
 * ndisc_recv_ns c02b0710: DAD=8.
 * ndisc_recv_ns c02b06c0: snprintf sizeof(acLogBuf)=0x80;
 * GPL ndisc.c declares that buffer using ATP_LOG_SIZE.
 * IPv4 log call sites pass 0x80 for ATP_LOG_LENGTH_128.
 */
#define ATP_LOG_TYPE_FIREWALL 0x00400000U
#define ATP_LOG_TYPE_DAD 8U
#define ATP_LOG_LEVEL_WARNING 0x10U
#define ATP_LOG_SIZE 128U
#define ATP_LOG_LENGTH_128 128U

/* ARM EABI declarations inferred from real call sites and return-value use. */
extern int syswatch_nl_send(unsigned int type, const void *data, unsigned int length);
extern int syswatch_sendLog(unsigned int type, unsigned int level,
                           unsigned int event, const char *text);
extern int syswatch_sendLogEx(unsigned int type, unsigned int level,
                             unsigned int event, const char *text);

#endif
