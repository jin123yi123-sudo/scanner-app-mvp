import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/annotation_stroke.dart';

void main() {
  test('annotation stroke round trips normalized payload', () {
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.red,
      normalizedWidth: 0.006,
      opacity: 1,
      points: [
        AnnotationPoint(0.1, 0.2),
        AnnotationPoint(0.3, 0.4),
      ],
    );

    expect(AnnotationStroke.tryFromJson(stroke.toJson()), stroke);
  });

  test('stroke rejects fewer than two valid points', () {
    expect(
      AnnotationStroke.tryFromJson({
        'tool': 'pen',
        'color': 'red',
        'width': 0.006,
        'opacity': 1.0,
        'points': [
          {'x': 0.1, 'y': 0.2},
        ],
      }),
      isNull,
    );
  });

  test('stroke clamps normalized numeric values', () {
    final stroke = AnnotationStroke.tryFromJson({
      'tool': 'highlighter',
      'color': 'yellow',
      'width': 2,
      'opacity': -1,
      'points': [
        {'x': -0.1, 'y': 0.2},
        {'x': 0.3, 'y': 1.4},
      ],
    });

    expect(
      stroke,
      AnnotationStroke(
        tool: AnnotationTool.highlighter,
        color: AnnotationColor.yellow,
        normalizedWidth: 1,
        opacity: 0,
        points: [
          AnnotationPoint(0, 0.2),
          AnnotationPoint(0.3, 1),
        ],
      ),
    );
  });

  test('stroke rejects unknown wire enum values', () {
    final payload = <String, Object?>{
      'tool': 'pencil',
      'color': 'red',
      'width': 0.006,
      'opacity': 1,
      'points': [
        {'x': 0.1, 'y': 0.2},
        {'x': 0.3, 'y': 0.4},
      ],
    };

    expect(AnnotationStroke.tryFromJson(payload), isNull);
    expect(
      AnnotationStroke.tryFromJson(
          {...payload, 'tool': 'pen', 'color': 'green'}),
      isNull,
    );
  });

  test('stroke snapshots and does not expose the caller points list', () {
    final source = [
      AnnotationPoint(0.1, 0.2),
      AnnotationPoint(0.3, 0.4),
    ];
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.black,
      normalizedWidth: 0.01,
      opacity: 1,
      points: source,
    );

    source.clear();

    expect(stroke.points, hasLength(2));
    expect(
      () => stroke.points.add(AnnotationPoint(0.5, 0.6)),
      throwsUnsupportedError,
    );
  });

  test('direct construction rejects non-finite numeric values', () {
    expect(() => AnnotationPoint(double.nan, 0), throwsArgumentError);
    expect(() => AnnotationPoint(0, double.infinity), throwsArgumentError);

    final points = [
      AnnotationPoint(0.1, 0.2),
      AnnotationPoint(0.3, 0.4),
    ];
    expect(
      () => AnnotationStroke(
        tool: AnnotationTool.pen,
        color: AnnotationColor.red,
        normalizedWidth: double.nan,
        opacity: 1,
        points: points,
      ),
      throwsArgumentError,
    );
    expect(
      () => AnnotationStroke(
        tool: AnnotationTool.pen,
        color: AnnotationColor.red,
        normalizedWidth: 0.006,
        opacity: double.negativeInfinity,
        points: points,
      ),
      throwsArgumentError,
    );
  });
}
