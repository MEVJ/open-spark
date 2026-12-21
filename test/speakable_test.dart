import 'package:open_spark/src/data/speakable.dart';
import 'package:test/test.dart';

void main() {
  test('reads words, not marks', () {
    expect(
      speakable('''
## Plan

1. **Pack** the `boxes`
- [x] See [the list](https://a.example/x) [1]
> Keep *calm* with snake_case_names and 2 * 3 * 4

```dart
void main() {}
```

| A | B |
|---|---|
| 1 | 2 |

---
Done.''').single,
      'Plan.\n\n1. Pack the boxes.\nSee the list.\n'
      'Keep calm with snake_case_names and 2 * 3 * 4\n\nDone.',
    );
  });

  test('has nothing to read in code, and splits long replies', () {
    expect(speakable('```\ncode\n```'), isEmpty);
    expect(speakable('```\nnot finished'), isEmpty);
    final parts = speakable('A sentence. ' * 1000);
    expect(parts.length, greaterThan(3));
    expect(parts.every((p) => p.length <= 3000), isTrue);
  });
}
