#include "DKMessageStudioRowPolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    assert(DKMessageStudioDecorateRow(false,false,1003,false));
    assert(DKMessageStudioDecorateRow(false,false,0,true));
    assert(DKMessageStudioDecorateRow(false,true,0,false));
    assert(DKMessageStudioDecorateRow(true,false,0,false));
    assert(!DKMessageStudioDecorateRow(false,false,1004,false));
    assert(DKMessageStudioBackingSize(393,239,393));
    assert(DKMessageStudioBackingSize(369,69,393));
    assert(!DKMessageStudioBackingSize(56,56,393));
    assert(!DKMessageStudioBackingSize(393,1,393));
    assert(!DKMessageStudioBackingSize(0,0,0));
    unsigned available = DKMessageStudioAvailableFilters(true,true,true,false);
    assert(available == 7); // Unsupported group detection cannot disable unread or pinned.
    assert(DKMessageStudioRowHidden(1,available,1,true,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(1,available,3,true,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(3,available,1,true,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(0,available,1,true,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(4,15,1,true,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(1,available,1,false,1,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(1,available,1,true,2,4,4,2,true,true));
    assert(!DKMessageStudioRowHidden(1,available,1,true,1,5,4,2,true,true));
    assert(!DKMessageStudioRowHidden(1,available,1,true,1,4,4,4,true,true));
    assert(!DKMessageStudioRowHidden(1,available,1,true,1,4,4,2,false,true));
    assert(!DKMessageStudioRowHidden(1,available,1,true,1,4,4,2,true,false));
    assert(DKMessageStudioAvailableFilters(false,true,true,true) == 1);
    puts("Message studio rows: independent compatibility, exact model binding, stale snapshots and native index guards passed");
    return 0;
}
