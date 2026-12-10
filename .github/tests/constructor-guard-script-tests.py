import importlib.util
import pathlib
import unittest
import sys

sys.dont_write_bytecode = True

script = pathlib.Path(__file__).resolve().parents[1] / 'scripts/guard-constructors.py'
spec = importlib.util.spec_from_file_location('guard_constructors', script)
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


class ConstructorGuardTests(unittest.TestCase):
    def check_idempotent(self, source, suffix, expected):
        result, count = guard.transform(source, suffix)
        self.assertEqual(count, expected)
        self.assertEqual(result.count(guard.GATE), expected)
        self.assertIn(guard.HEADER, result)
        self.assertEqual(guard.transform(result, suffix)[0], result)
        return result

    def test_explicit_logos_and_native(self):
        self.check_idempotent('%ctor { %init; }\n__attribute__((constructor)) static void Start(void) {}', '.xm', 2)

    def test_existing_ctor_still_requires_guarded_ungrouped_init(self):
        result = self.check_idempotent('%hook Example\n- (void)go { %orig; }\n%end\n%ctor { registerSettings(); }', '.xm', 2)
        self.assertEqual(result.count('%ctor'), 2)
        self.assertEqual(result.count('%init;'), 1)

    def test_named_group_init_does_not_cover_ungrouped_hooks(self):
        self.check_idempotent('%hook Example\n%end\n%group Named\n%hook Other\n%end\n%end\n%ctor { %init(Named); }', '.xm', 2)

    def test_generated_initializer_requires_first_statement_guard(self):
        self.assertEqual(guard.verify_generated('static __attribute__((constructor)) void Generated(void) { '+guard.GATE+' initialize(); }'), 1)
        with self.assertRaises(ValueError):
            guard.verify_generated('static __attribute__((constructor)) void Generated(void) { initialize(); }')
        with self.assertRaises(ValueError):
            guard.verify_generated('static __attribute__((constructor)) void Generated(void) { initialize(); '+guard.GATE+' }')

    def test_implicit_logos(self):
        result = self.check_idempotent('%hook Example\n- (void)go { %orig; }\n%end\n', '.xm', 1)
        self.assertIn('%init;', result)

    def test_comments_and_literals_are_not_initializers(self):
        source = '// %ctor {\nNSString *a = @"%ctor { constructor"; /* __attribute__((constructor)) */\n'
        self.assertEqual(guard.transform(source, '.m'), (source, 0))

    def test_cpp_and_constructor_priority(self):
        result = self.check_idempotent('__attribute__((constructor(101)))\nstatic void Start() {}', '.cpp', 1)
        self.assertTrue(result.startswith('#include'))

    def test_unknown_constructor_fails(self):
        with self.assertRaises(ValueError):
            guard.transform('__attribute__((used, constructor)) static void Start(void) {}', '.m')

    def test_crlf_kept(self):
        result = self.check_idempotent('%ctor {\r\n    %init;\r\n}\r\n', '.xm', 1)
        self.assertNotIn('\n', result.replace('\r\n', ''))

    def test_license_gate_covers_explicit_and_implicit_feature_initializers(self):
        source, count = guard.transform('%hook Example\n%end\n%ctor { registerSettings(); }', '.xm')
        self.assertEqual(count, 2)
        result = guard.apply_license_gate(source, '.xm')
        self.assertEqual(result.count(guard.LICENSE_GATE), 2)
        self.assertIn('#import "DKLicense.h"', result)
        self.assertEqual(guard.apply_license_gate(result, '.xm'), result)

    def test_license_gate_ignores_literals_and_keeps_crlf(self):
        source = '// ' + guard.GATE + '\r\nNSString *s = @"' + guard.GATE + '";\r\n'
        self.assertEqual(guard.apply_license_gate(source, '.m'), source)
        guarded, _ = guard.transform('%ctor {\r\n    %init;\r\n}\r\n', '.xm')
        result = guard.apply_license_gate(guarded, '.xm')
        self.assertNotIn('\n', result.replace('\r\n', ''))

    def test_generated_feature_requires_license_before_work(self):
        prefix = 'static __attribute__((constructor)) void Generated(void) { '
        self.assertEqual(guard.verify_generated(prefix + guard.GATE + guard.LICENSE_GATE + ' initialize(); }', True), 1)
        for body in [guard.GATE + ' initialize();', guard.GATE + ' initialize(); ' + guard.LICENSE_GATE]:
            with self.assertRaises(ValueError):
                guard.verify_generated(prefix + body + ' }', True)


if __name__ == '__main__':
    unittest.main()
