#include "DY778AutoSparkPolicy.h"
#include "DY778SparkPolicy.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    int64_t user = 0;
    assert(DY778AutoSparkUserID("9223372036854775807", &user) && user == INT64_MAX);
    const char *invalid[] = {NULL, "", "0", "01", "-12", "12x", " 12", "12 ", "9223372036854775808"};
    for (size_t i = 0; i < sizeof(invalid) / sizeof(*invalid); i++) assert(!DY778AutoSparkUserID(invalid[i], NULL));
    assert(DY778AutoSparkMinute(0) && DY778AutoSparkMinute(1439));
    assert(!DY778AutoSparkMinute(-1) && !DY778AutoSparkMinute(1440));
    assert(!DY778AutoSparkDue(true, true, true, true, 539, 540, 20261210, 0));
    assert(DY778AutoSparkDue(true, true, true, true, 540, 540, 20261210, 0));
    assert(DY778AutoSparkDue(true, true, true, true, 1439, 540, 20261210, 20261209));
    assert(!DY778AutoSparkDue(true, true, true, true, 1439, 540, 20261210, 20261210));
    assert(!DY778AutoSparkDue(true, true, true, true, 1439, 540, 20261210, 20261211));
    assert(DY778AutoSparkDue(true, true, true, true, 0, 0, 20270101, 20261231));
    assert(!DY778AutoSparkDue(false, true, true, true, 540, 540, 20261210, 0));
    assert(!DY778AutoSparkDue(true, false, true, true, 540, 540, 20261210, 0));
    assert(!DY778AutoSparkDue(true, true, false, true, 540, 540, 20261210, 0));
    assert(!DY778AutoSparkDue(true, true, true, false, 540, 540, 20261210, 0));
    assert(!DY778AutoSparkDue(true, true, true, true, 540, -1, 20261210, 0));
    assert(!DY778AutoSparkDue(true, true, true, true, 1440, 0, 20261210, 0));
    char peer[33];
    assert(DY778SparkSingleChatPeer("0:1:123:456", "123", peer, sizeof(peer)) && !strcmp(peer, "456"));
    assert(!DY778SparkSingleChatBindingMatches("0:1:123:456", "123", "789", "456"));
    assert(!DY778SparkSingleChatBindingMatches("0:1:123:456", "123", "123", "789"));
    puts("Auto spark policy tests passed");
    return 0;
}
