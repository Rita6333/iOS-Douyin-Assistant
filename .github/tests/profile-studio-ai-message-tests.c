#include "DY778AIMessagePolicy.h"
#include <assert.h>
#include <stdio.h>

static void TestReplyEligibility(void) {
    assert(DY778AIMessageShouldRespond(true,true,true,true,true,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(false,true,true,true,true,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,false,true,true,true,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,false,true,true,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,false,true,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,true,false,true,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,true,true,false,true,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,true,true,true,false,true,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,true,true,true,true,false,true));
    assert(!DY778AIMessageShouldRespond(true,true,true,true,true,true,true,true,false));
}

static void TestRateLimit(void) {
    assert(DY778AIMessageRateAllows(0,30));
    assert(DY778AIMessageRateAllows(19,30));
    assert(!DY778AIMessageRateAllows(20,30));
    assert(!DY778AIMessageRateAllows(0,29.99));
    assert(!DY778AIMessageRateAllows(1,-1));
}

int main(void) {
    TestReplyEligibility();
    TestRateLimit();
    puts("AI reply policy passed: account activity, direct incoming text, fresh IDs, provider setup and per-chat limits");
    return 0;
}
