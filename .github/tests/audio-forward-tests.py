#!/usr/bin/env python3
"""Run the production audio-forward hooks against Foundation message fixtures.

Run on macOS with Xcode command-line tools. --emit-only PATH writes the same
fixture for cross-target syntax checks without requiring a macOS runtime.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile


SOURCE = Path(__file__).resolve().parents[2] / "src/Features/ChatInput/DKAudioForward.m"
FUNCTIONS = (
    "DKAudioForwardEnabled",
    "DKAudioForwardMenu",
    "DKAudioForwardGetterType",
    "DKAudioForwardInstall",
)


def function(source, name):
    """Extract a complete production function, ignoring braces in comments/text."""
    match = re.search(r"^static[^\n]*\b" + re.escape(name) + r"\s*\(", source, re.M)
    if not match:
        raise ValueError(f"Production function not found: {name}")
    brace = source.index("{", match.end())
    token = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')
    depth = 0
    for item in token.finditer(source, brace):
        if item.group() == "{":
            depth += 1
        elif item.group() == "}":
            depth -= 1
            if not depth:
                return source[match.start():item.end()]
    raise ValueError(f"Unterminated production function: {name}")


PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static NSString *DKKeyAudioForward;
static BOOL FixtureAuthorized = YES;
static BOOL DKLicenseIsAuthorized(void) { return FixtureAuthorized; }
static char kDKAudioForwardInstalled;
'''


FIXTURES = r'''
static char kFixtureForwardValue, kFixtureMenuValue;
static NSUInteger FixtureForwardCalls, FixtureMenuCalls, FixtureClassCount;
static SEL ForwardSelector(void) { return NSSelectorFromString(@"isSupportForward"); }
static SEL MenuSelector(void) { return NSSelectorFromString(@"supportMessageMenuTypeList"); }

static bool FixtureBoolForward(id message, SEL selector) {
    (void)selector;
    FixtureForwardCalls++;
    return [objc_getAssociatedObject(message, &kFixtureForwardValue) boolValue];
}
static signed char FixtureCharForward(id message, SEL selector) {
    (void)selector;
    FixtureForwardCalls++;
    return [objc_getAssociatedObject(message, &kFixtureForwardValue) charValue];
}
static int FixtureIntegerForward(id message, SEL selector) {
    (void)message; (void)selector;
    assert(!"An unsupported integer getter was invoked");
    return 42;
}
static bool FixtureForwardWithExtraArgument(id message, SEL selector, id extra) {
    (void)message; (void)selector; (void)extra;
    assert(!"An unsupported getter arity was invoked");
    return false;
}
static id FixtureMenu(id message, SEL selector) {
    (void)selector;
    FixtureMenuCalls++;
    return objc_getAssociatedObject(message, &kFixtureMenuValue);
}
static int FixtureIntegerMenu(id message, SEL selector) {
    (void)message; (void)selector;
    assert(!"An unsupported menu getter was invoked");
    return 42;
}
static id FixtureMenuWithExtraArgument(id message, SEL selector, id extra) {
    (void)message; (void)selector; (void)extra;
    assert(!"An unsupported menu arity was invoked");
    return nil;
}

static Class FixtureClass(Class superclass, IMP forward, const char *forwardTypes,
                          IMP menu, const char *menuTypes) {
    NSString *name = [NSString stringWithFormat:@"AudioForwardFixture_%d_%lu",
        getpid(), (unsigned long)++FixtureClassCount];
    Class cls = objc_allocateClassPair(superclass ?: NSObject.class, name.UTF8String, 0);
    assert(cls);
    if (forward) assert(class_addMethod(cls, ForwardSelector(), forward, forwardTypes));
    if (menu) assert(class_addMethod(cls, MenuSelector(), menu, menuTypes));
    objc_registerClassPair(cls);
    return cls;
}
static id FixtureMessage(Class cls, NSNumber *forwardValue, id menuValue) {
    id message = [cls new];
    objc_setAssociatedObject(message, &kFixtureForwardValue, forwardValue, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(message, &kFixtureMenuValue, menuValue, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return message;
}
static bool GetBoolForward(id message) {
    return ((bool (*)(id, SEL))objc_msgSend)(message, ForwardSelector());
}
static signed char GetCharForward(id message) {
    return ((signed char (*)(id, SEL))objc_msgSend)(message, ForwardSelector());
}
static id GetMenu(id message) {
    return ((id (*)(id, SEL))objc_msgSend)(message, MenuSelector());
}
static NSUInteger ForwardItemCount(NSArray *items) {
    NSUInteger count = 0;
    for (id item in items) if ([item isEqual:@3]) count++;
    return count;
}
static void AssertRejected(Class cls) {
    IMP forward = class_getMethodImplementation(cls, ForwardSelector());
    IMP menu = class_getMethodImplementation(cls, MenuSelector());
    assert(!DKAudioForwardInstall(cls));
    assert(class_getMethodImplementation(cls, ForwardSelector()) == forward);
    assert(class_getMethodImplementation(cls, MenuSelector()) == menu);
    assert(!objc_getAssociatedObject(cls, &kDKAudioForwardInstalled));
}

static void TestDefaultDisabledAndAuthorization(NSUserDefaults *preferences) {
    Class cls = FixtureClass(Nil, (IMP)FixtureBoolForward, "B@:", (IMP)FixtureMenu, "@@:");
    NSMutableArray *original = [NSMutableArray arrayWithArray:@[@1, @4]];
    id message = FixtureMessage(cls, @NO, original);
    assert(![preferences objectForKey:DKKeyAudioForward]);
    assert(!DKAudioForwardEnabled());
    assert(DKAudioForwardInstall(cls));

    // No saved preference and an explicit off switch both preserve native data.
    assert(!GetBoolForward(message) && GetMenu(message) == original);
    [preferences setBool:NO forKey:DKKeyAudioForward];
    assert(!GetBoolForward(message) && GetMenu(message) == original);
    id nativeAllowed = FixtureMessage(cls, @YES, original);
    assert(GetBoolForward(nativeAllowed));

    [preferences setBool:YES forKey:DKKeyAudioForward];
    FixtureAuthorized = NO;
    assert(!DKAudioForwardEnabled());
    assert(!GetBoolForward(message) && GetMenu(message) == original);
    assert(GetBoolForward(nativeAllowed));

    FixtureAuthorized = YES;
    assert(DKAudioForwardEnabled());
    NSUInteger callsBefore = FixtureForwardCalls;
    assert(GetBoolForward(message));
    assert(FixtureForwardCalls == callsBefore);
    callsBefore = FixtureMenuCalls;
    NSArray *result = GetMenu(message);
    assert(FixtureMenuCalls == callsBefore + 1);
    assert((result != original && [result isEqual:@[@1, @4, @3]]));
    assert(([original isEqual:@[@1, @4]]));
    assert(ForwardItemCount(GetMenu(message)) == 1);
    assert(([original isEqual:@[@1, @4]]));

    // Authorization and preferences are re-read after installation.
    FixtureAuthorized = NO;
    assert(!GetBoolForward(message) && GetMenu(message) == original);
    FixtureAuthorized = YES;
    [preferences setBool:NO forKey:DKKeyAudioForward];
    assert(!GetBoolForward(message) && GetMenu(message) == original);
    [preferences setBool:YES forKey:DKKeyAudioForward];
    assert(GetBoolForward(message));

    IMP installedForward = class_getMethodImplementation(cls, ForwardSelector());
    IMP installedMenu = class_getMethodImplementation(cls, MenuSelector());
    assert(DKAudioForwardInstall(cls));
    assert(class_getMethodImplementation(cls, ForwardSelector()) == installedForward);
    assert(class_getMethodImplementation(cls, MenuSelector()) == installedMenu);
    assert(ForwardItemCount(GetMenu(message)) == 1);
}

static void TestMenuShapes(NSUserDefaults *preferences) {
    FixtureAuthorized = YES;
    [preferences setBool:YES forKey:DKKeyAudioForward];
    NSArray *alreadyPresent = @[@1, @3, @4];
    assert(DKAudioForwardMenu(alreadyPresent) == alreadyPresent);
    NSMutableArray *mutablePresent = [alreadyPresent mutableCopy];
    assert(DKAudioForwardMenu(mutablePresent) == mutablePresent);
    assert(ForwardItemCount(mutablePresent) == 1);
    assert([DKAudioForwardMenu(nil) isEqual:@[@3]]);
    assert([DKAudioForwardMenu(@[]) isEqual:@[@3]]);
    id invalid = @42;
    assert(DKAudioForwardMenu(invalid) == invalid);
    [preferences setBool:NO forKey:DKKeyAudioForward];
    assert(DKAudioForwardMenu(nil) == nil);
    assert(DKAudioForwardMenu(alreadyPresent) == alreadyPresent);
    assert(DKAudioForwardMenu(invalid) == invalid);
}

static void TestSignaturesAndFailures(NSUserDefaults *preferences) {
    assert(!DKAudioForwardInstall(Nil));
    AssertRejected(FixtureClass(Nil, NULL, NULL, NULL, NULL));
    AssertRejected(FixtureClass(Nil, (IMP)FixtureBoolForward, "B@:", NULL, NULL));
    AssertRejected(FixtureClass(Nil, NULL, NULL, (IMP)FixtureMenu, "@@:"));
    AssertRejected(FixtureClass(Nil, (IMP)FixtureIntegerForward, "i@:", (IMP)FixtureMenu, "@@:"));
    AssertRejected(FixtureClass(Nil, (IMP)FixtureForwardWithExtraArgument, "B@:@", (IMP)FixtureMenu, "@@:"));
    AssertRejected(FixtureClass(Nil, (IMP)FixtureBoolForward, "B@:", (IMP)FixtureIntegerMenu, "i@:"));
    AssertRejected(FixtureClass(Nil, (IMP)FixtureBoolForward, "B@:", (IMP)FixtureMenuWithExtraArgument, "@@:@"));

    // Legacy signed-char BOOL must call its original through the same ABI.
    Class charClass = FixtureClass(Nil, (IMP)FixtureCharForward, "c@:", (IMP)FixtureMenu, "@@:");
    id message = FixtureMessage(charClass, @(-7), @[@1]);
    assert(DKAudioForwardInstall(charClass));
    [preferences setBool:NO forKey:DKKeyAudioForward];
    assert(GetCharForward(message) == -7);
    [preferences setBool:YES forKey:DKKeyAudioForward];
    assert(GetCharForward(message) == 1);
    FixtureAuthorized = NO;
    assert(GetCharForward(message) == -7);
    FixtureAuthorized = YES;
    IMP forward = class_getMethodImplementation(charClass, ForwardSelector());
    IMP menu = class_getMethodImplementation(charClass, MenuSelector());
    assert(DKAudioForwardInstall(charClass));
    assert(class_getMethodImplementation(charClass, ForwardSelector()) == forward);
    assert(class_getMethodImplementation(charClass, MenuSelector()) == menu);
    assert(ForwardItemCount(GetMenu(message)) == 1);

    Class qualified = FixtureClass(Nil, (IMP)FixtureBoolForward, "rB@:", (IMP)FixtureMenu, "r@@:");
    assert(DKAudioForwardInstall(qualified));
    assert(GetBoolForward(FixtureMessage(qualified, @NO, nil)));
}

static void TestInheritedMethods(NSUserDefaults *preferences) {
    FixtureAuthorized = YES;
    [preferences setBool:YES forKey:DKKeyAudioForward];
    Class base = FixtureClass(Nil, (IMP)FixtureBoolForward, "B@:", (IMP)FixtureMenu, "@@:");
    Class audio = FixtureClass(base, NULL, NULL, NULL, NULL);
    Class sibling = FixtureClass(base, NULL, NULL, NULL, NULL);
    IMP baseForward = class_getMethodImplementation(base, ForwardSelector());
    IMP baseMenu = class_getMethodImplementation(base, MenuSelector());
    NSArray *original = @[@1, @4];
    id audioMessage = FixtureMessage(audio, @NO, original);
    id baseMessage = FixtureMessage(base, @NO, original);
    id siblingMessage = FixtureMessage(sibling, @NO, original);
    assert(DKAudioForwardInstall(audio));
    assert(GetBoolForward(audioMessage));
    assert(([GetMenu(audioMessage) isEqual:@[@1, @4, @3]]));
    assert(class_getMethodImplementation(base, ForwardSelector()) == baseForward);
    assert(class_getMethodImplementation(base, MenuSelector()) == baseMenu);
    assert(!GetBoolForward(baseMessage) && GetMenu(baseMessage) == original);
    assert(!GetBoolForward(siblingMessage) && GetMenu(siblingMessage) == original);
    assert(!objc_getAssociatedObject(base, &kDKAudioForwardInstalled));
    assert(!objc_getAssociatedObject(sibling, &kDKAudioForwardInstalled));
}

int main(void) {
    @autoreleasepool {
        DKKeyAudioForward = [NSString stringWithFormat:@"audio-forward.fixture.%d", getpid()];
        NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
        [preferences removeObjectForKey:DKKeyAudioForward];
        @try {
            TestDefaultDisabledAndAuthorization(preferences);
            TestMenuShapes(preferences);
            TestSignaturesAndFailures(preferences);
            TestInheritedMethods(preferences);
            puts("Audio forwarding: native fallback, authorization, menu integrity, ABI validation, inheritance and idempotence passed");
        } @finally {
            [preferences removeObjectForKey:DKKeyAudioForward];
        }
    }
    return 0;
}
'''


def fixture():
    source = SOURCE.read_text(encoding="utf-8-sig")
    return PREAMBLE + "\n\n".join(function(source, name) for name in FUNCTIONS) + FIXTURES


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emit-only", type=Path, metavar="PATH")
    args = parser.parse_args()
    text = fixture()
    if args.emit_only:
        args.emit_only.parent.mkdir(parents=True, exist_ok=True)
        args.emit_only.write_text(text, encoding="utf-8")
        print(f"Emitted audio-forward fixture: {args.emit_only}")
        return
    if sys.platform != "darwin":
        parser.error("Foundation runtime tests require macOS; use --emit-only PATH for an iOS syntax check")
    with tempfile.TemporaryDirectory(prefix="audio-forward-tests-") as temporary:
        root = Path(temporary)
        implementation, executable = root / "fixture.m", root / "fixture"
        implementation.write_text(text, encoding="utf-8")
        subprocess.run([
            "xcrun", "clang", "-fobjc-arc", "-fblocks", "-std=gnu11",
            "-Wall", "-Wextra", "-Werror", "-framework", "Foundation",
            str(implementation), "-o", str(executable),
        ], check=True)
        subprocess.run([str(executable)], check=True)


if __name__ == "__main__":
    main()
