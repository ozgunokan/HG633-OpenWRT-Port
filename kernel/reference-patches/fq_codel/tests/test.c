#include "mock.h"
#include "uapi_fq.h"
#include "sch_fq_codel.c"

static struct Qdisc S;
static struct fq_codel_sched_data *Q;
static int fails;
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static struct sk_buff *mkpkt4(u32 src, u32 dst, u8 proto, u16 sport, u16 dport, unsigned len, int frag)
{
	struct sk_buff *skb = calloc(1, sizeof(*skb));
	struct iphdr *ip;
	static int id;

	skb->len = 16 + 20 + 8;
	skb->data = calloc(1, skb->len);
	skb->network_offset = 16; /* NET_IP_ALIGN like */
	skb->protocol = htons(ETH_P_IP);
	ip = (struct iphdr *)(skb->data + 16);
	ip->ihl = 5; ip->version = 4; ip->protocol = proto;
	ip->saddr = src; ip->daddr = dst;
	ip->frag_off = frag ? htons(IP_MF) : 0;
	*(u16 *)(skb->data + 36) = htons(sport);
	*(u16 *)(skb->data + 38) = htons(dport);
	qdisc_skb_cb(skb)->pkt_len = len;
	skb->id = ++id;
	skbs_alive++;
	return skb;
}

static void check_invariants(const char *where)
{
	u32 qlen = 0, backlog = 0, i;

	for (i = 0; i < Q->flows_cnt; i++) {
		u32 fb = 0;
		struct sk_buff *s;

		for (s = Q->flows[i].head; s; s = s->next) {
			qlen++;
			fb += qdisc_pkt_len(s);
		}
		CHECK(fb == Q->backlogs[i], "%s: flow %u backlog %u != %u", where, i, fb, Q->backlogs[i]);
		backlog += fb;
	}
	CHECK(qlen == S.q.qlen, "%s: qlen %u != sch qlen %u", where, qlen, S.q.qlen);
	CHECK(backlog == S.qstats.backlog, "%s: backlog %u != sch backlog %u", where, backlog, S.qstats.backlog);
	CHECK((u32)skbs_alive == qlen, "%s: leaked/alive skbs %d vs queued %u", where, skbs_alive, qlen);
}

static void setup(void)
{
	memset(&S, 0, sizeof(S));
	S.handle = 0x10000;
	S.dequeue = fq_codel_dequeue;
	Q = qdisc_priv(&S);
	tree_decreased = 0;
	mock_now_ns = 1000000000ULL;
	CHECK(fq_codel_init(&S, NULL) == 0, "init");
}

static void teardown(void)
{
	fq_codel_reset(&S);
	check_invariants("teardown-reset");
	fq_codel_destroy(&S);
	CHECK(skbs_alive == 0, "skbs leaked: %d", skbs_alive);
}

static void test_defaults_and_hash(void)
{
	struct sk_buff *a, *b, *c, *d;

	setup();
	CHECK(Q->limit == 10240 && Q->flows_cnt == 1024 && Q->quantum == 1514, "defaults %u %u %u", Q->limit, Q->flows_cnt, Q->quantum);
	CHECK(Q->cparams.ecn, "ecn default on");
	CHECK(codel_time_to_us(Q->cparams.target) == 4999 || codel_time_to_us(Q->cparams.target) == 5000, "target %u", codel_time_to_us(Q->cparams.target));
	a = mkpkt4(1, 2, 6, 1000, 80, 100, 0);
	b = mkpkt4(1, 2, 6, 1000, 80, 100, 0);
	c = mkpkt4(1, 2, 6, 1001, 80, 100, 0);
	d = mkpkt4(1, 2, 6, 1000, 80, 100, 1); /* fragment: hashed without ports */
	CHECK(fq_codel_hash(Q, a) == fq_codel_hash(Q, b), "same 5-tuple same bucket");
	CHECK(fq_codel_flow_hash(Q, a) != fq_codel_flow_hash(Q, c), "different port, different hash");
	CHECK(fq_codel_flow_hash(Q, d) == jhash_3words(2, 1 ^ 6, 0, Q->perturbation), "fragment hashed w/o ports");
	kfree_skb(a); kfree_skb(b); kfree_skb(c); kfree_skb(d);
	teardown();
}

static void test_basic_fifo_and_drr(void)
{
	int i, f, n = 0, served_first[4] = {0};
	struct sk_buff *skb;

	setup();
	for (i = 0; i < 25; i++)
		for (f = 0; f < 4; f++)
			CHECK(fq_codel_enqueue(mkpkt4(10 + f, 99, 17, 5000 + f, 53, 1500, 0), &S) == NET_XMIT_SUCCESS, "enq");
	check_invariants("after enqueue 100");
	CHECK(S.q.qlen == 100, "qlen 100 (%u)", S.q.qlen);
	CHECK(Q->new_flow_count == 4, "4 new flows (%u)", Q->new_flow_count);
	/* DRR: 1500B pkts, quantum 1514B -> each flow sends 2 pkts in its first round */
	for (i = 0; i < 8; i++) {
		struct iphdr *ip;

		skb = fq_codel_dequeue(&S);
		ip = (struct iphdr *)(skb->data + 16);
		served_first[ip->saddr - 10]++;
		kfree_skb(skb);
		n++;
	}
	for (f = 0; f < 4; f++)
		CHECK(served_first[f] == 2, "round robin fairness flow %d served %d", f, served_first[f]);
	while ((skb = fq_codel_dequeue(&S)) != NULL) {
		kfree_skb(skb);
		n++;
	}
	CHECK(n == 100, "dequeued %d", n);
	CHECK(S.qstats.drops == 0 && Q->cstats.drop_count == 0, "no drops without delay");
	CHECK(S.bstats.packets == 100 && S.bstats.bytes == 150000, "bstats %u %llu", S.bstats.packets, (unsigned long long)S.bstats.bytes);
	check_invariants("after drain");
	CHECK(list_empty(&Q->new_flows) && list_empty(&Q->old_flows), "lists empty after drain");
	teardown();
}

static void test_limit_drop(void)
{
	int i, ret, cn = 0;

	setup();
	Q->limit = 50;
	for (i = 0; i < 60; i++) {
		ret = fq_codel_enqueue(mkpkt4(1, 2, 6, 1, 1, 1000, 0), &S); /* fat flow */
		if (ret == NET_XMIT_CN)
			cn++;
	}
	CHECK(S.q.qlen == 50, "qlen capped at limit (%u)", S.q.qlen);
	CHECK(cn == 10, "fat flow got NET_XMIT_CN 10 times (%d)", cn);
	CHECK(Q->drop_overlimit == 10 && S.qstats.drops == 10, "overlimit %u drops %u", Q->drop_overlimit, S.qstats.drops);
	/* thin flow arriving at a full queue: fat flow is dropped, thin gets SUCCESS */
	tree_decreased = 0;
	ret = fq_codel_enqueue(mkpkt4(7, 2, 6, 9, 9, 100, 0), &S);
	CHECK(ret == NET_XMIT_SUCCESS, "thin flow success (%d)", ret);
	CHECK(tree_decreased == 1, "parent qlen corrected by 1 (%u)", tree_decreased);
	CHECK(S.q.qlen == 50, "still at limit");
	check_invariants("after limit");
	/* ->drop returns a length and drops from the fattest flow */
	CHECK(fq_codel_qdisc_drop(&S) == 1000, "qdisc_drop returns len");
	check_invariants("after qdisc_drop");
	teardown();
	setup();
	CHECK(fq_codel_qdisc_drop(&S) == 0, "qdisc_drop on empty queue returns 0");
	teardown();
}

static void test_codel_drops(int ect)
{
	int i, out = 0;
	struct sk_buff *skb;
	u32 max_sojourn_us = 0;

	setup();
	/* single bulk flow: 2000 pkts enqueued at once, link drains 1 pkt/ms
	 * -> sojourn time grows far beyond target (5ms) for > interval */
	for (i = 0; i < 2000; i++) {
		skb = mkpkt4(1, 2, 6, 1, 1, 1500, 0);
		skb->ect = ect;
		fq_codel_enqueue(skb, &S);
	}
	for (i = 0; i < 400; i++) {
		mock_now_ns += 1000000; /* 1 ms */
		skb = fq_codel_dequeue(&S);
		if (!skb)
			break;
		if (codel_time_to_us(Q->flows[fq_codel_hash(Q, skb)].cvars.ldelay) > max_sojourn_us)
			max_sojourn_us = codel_time_to_us(Q->flows[fq_codel_hash(Q, skb)].cvars.ldelay);
		kfree_skb(skb);
		out++;
		check_invariants("codel loop");
	}
	if (ect) {
		CHECK(Q->cstats.ecn_mark > 0, "ECN marks expected (%u)", Q->cstats.ecn_mark);
		CHECK(S.qstats.drops == 0, "no drops when ECT (%u)", S.qstats.drops);
	} else {
		CHECK(S.qstats.drops > 0, "CoDel drops expected (%u)", S.qstats.drops);
		CHECK(S.qstats.drops + tree_decreased >= S.qstats.drops, "tree decrease tracked");
		CHECK(tree_decreased + Q->cstats.drop_count == S.qstats.drops,
		      "every codel drop reported upstream (%u + pending %u vs %u)", tree_decreased, Q->cstats.drop_count, S.qstats.drops);
	}
	skb = mkpkt4(1, 2, 6, 1, 1, 1, 0);
	printf("  codel %s: dequeued=%d drops=%u ecn_marks=%u count=%u max_sojourn=%ums\n",
	       ect ? "ECT " : "noECT", out, S.qstats.drops, Q->cstats.ecn_mark,
	       Q->flows[fq_codel_hash(Q, skb)].cvars.count, max_sojourn_us / 1000);
	kfree_skb(skb);
	teardown();
}

static void test_change(void)
{
	struct nlattr attrs[3] = {
		{ 0, TCA_FQ_CODEL_LIMIT, 20 },
		{ 0, TCA_FQ_CODEL_TARGET, 2000 },
		{ 0, TCA_FQ_CODEL_ECN, 0 },
	};
	struct nlattr dummy;
	int i;

	setup();
	for (i = 0; i < 40; i++)
		fq_codel_enqueue(mkpkt4(i, 2, 6, 1, 1, 500, 0), &S);
	mock_attrs = attrs; mock_nattrs = 3; tree_decreased = 0;
	CHECK(fq_codel_change(&S, &dummy) == 0, "change ok");
	CHECK(Q->limit == 20 && S.q.qlen == 20, "limit applied, qlen trimmed (%u)", S.q.qlen);
	CHECK(tree_decreased == 20, "parents told about 20 drops (%u)", tree_decreased);
	CHECK(codel_time_to_us(Q->cparams.target) >= 1999 && codel_time_to_us(Q->cparams.target) <= 2000, "target 2ms");
	CHECK(!Q->cparams.ecn, "ecn off");
	check_invariants("after change");
	{
		struct nlattr f = { 0, TCA_FQ_CODEL_FLOWS, 16 };
		mock_attrs = &f; mock_nattrs = 1;
		CHECK(fq_codel_change(&S, &dummy) == -EINVAL, "flows cannot change after init");
	}
	mock_nattrs = 0;
	teardown();

	/* flows at init time */
	{
		struct nlattr f = { 0, TCA_FQ_CODEL_FLOWS, 16 };
		memset(&S, 0, sizeof(S));
		S.dequeue = fq_codel_dequeue;
		Q = qdisc_priv(&S);
		mock_attrs = &f; mock_nattrs = 1;
		CHECK(fq_codel_init(&S, &dummy) == 0 && Q->flows_cnt == 16, "flows=16 at init");
		mock_nattrs = 0;
		for (i = 0; i < 200; i++)
			fq_codel_enqueue(mkpkt4(i, 2, 6, i, 1, 100, 0), &S);
		check_invariants("16 flows");
		teardown();
	}
}

static void test_peek_and_reset(void)
{
	int i;
	struct sk_buff *p;

	setup();
	for (i = 0; i < 10; i++)
		fq_codel_enqueue(mkpkt4(i, 2, 6, 1, 1, 100, 0), &S);
	p = qdisc_peek_dequeued(&S);
	CHECK(p != NULL && qdisc_peek_dequeued(&S) == p, "peek stable");
	S.gso_skb = NULL;
	kfree_skb(p);
	fq_codel_reset(&S);
	check_invariants("after reset");
	CHECK(S.q.qlen == 0 && S.qstats.backlog == 0, "reset clears");
	CHECK(list_empty(&Q->new_flows) && list_empty(&Q->old_flows), "reset clears lists");
	CHECK(fq_codel_dequeue(&S) == NULL, "empty after reset");
	/* qdisc must be usable after reset */
	fq_codel_enqueue(mkpkt4(1, 2, 6, 1, 1, 100, 0), &S);
	p = fq_codel_dequeue(&S);
	CHECK(p != NULL, "usable after reset");
	kfree_skb(p);
	teardown();
}


static void test_fuzz(void)
{
	unsigned seed = 12345, step;
	struct sk_buff *skb;
	u32 deq = 0;

	setup();
	Q->limit = 300;
	for (step = 0; step < 200000; step++) {
		unsigned r = rand_r(&seed) % 100;

		if (r < 55) {
			skb = mkpkt4(rand_r(&seed) % 40, 9, (rand_r(&seed) & 1) ? 6 : 17,
				     rand_r(&seed) % 8, 80, 64 + rand_r(&seed) % 1450, rand_r(&seed) % 50 == 0);
			skb->ect = rand_r(&seed) % 3 == 0;
			fq_codel_enqueue(skb, &S);
		} else if (r < 95) {
			mock_now_ns += (rand_r(&seed) % 3000) * 1000ULL;
			skb = fq_codel_dequeue(&S);
			if (skb) { kfree_skb(skb); deq++; }
		} else if (r < 98) {
			fq_codel_qdisc_drop(&S);
		} else if (r < 99 && rand_r(&seed) % 50 == 0) {
			fq_codel_reset(&S);
		} else {
			mock_now_ns += 50000000ULL;
		}
		if ((step & 63) == 0)
			check_invariants("fuzz");
		if (fails > 5)
			break;
	}
	check_invariants("fuzz end");
	printf("  fuzz: 200k ops, dequeued=%u drops=%u ecn=%u overlimit=%u\n", deq, S.qstats.drops, Q->cstats.ecn_mark, Q->drop_overlimit);
	teardown();
}


static void test_quantum_bounds(void)
{
    struct nlattr a = { 0, TCA_FQ_CODEL_QUANTUM, 0x80000000U }, dummy;
    setup();mock_attrs=&a;mock_nattrs=1;
    CHECK(fq_codel_change(&S,&dummy)==-EINVAL,"reject quantum that stalls signed deficit");
    a.val=0xffffffffU;
    CHECK(fq_codel_change(&S,&dummy)==-EINVAL,"reject UINT_MAX quantum");
    a.val=1U<<20;
    CHECK(fq_codel_change(&S,&dummy)==0,"accept maximum safe quantum");
    mock_nattrs=0;teardown();
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	printf("fq_codel 2.6.30 backport harness\n");
	test_defaults_and_hash();
	test_basic_fifo_and_drr();
	test_limit_drop();
	test_codel_drops(0);
	test_codel_drops(1);
	test_change();
	test_quantum_bounds();
	test_peek_and_reset();
	test_fuzz();
	printf("%s (%d failures)\n", fails ? "FAILED" : "ALL PASSED", fails);
	return fails != 0;
}
