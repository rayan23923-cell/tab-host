import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/models/patient.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/patient_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/screens/model3d_viewer_screen.dart';
import 'package:azo_clinic/widgets/patient_models_tab.dart';
import 'package:azo_clinic/widgets/stl_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'stl_test_helpers.dart';

class FakeL10n extends ChangeNotifier implements L10nProvider {
  @override
  String translate(String key, {Map<String, dynamic>? arguments}) => key;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePermissions extends ChangeNotifier implements PermissionProvider {
  FakePermissions({required this.canModifyData});
  @override
  final bool canModifyData;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Keeps one patient's model list in memory and records what the tab asked the provider to do.
class FakePatients extends ChangeNotifier implements PatientProvider {
  FakePatients({this.uploadSucceeds = true});

  final bool uploadSucceeds;
  Patient patient = Patient(id: 'p1', name: 'Test Patient', age: '30', sex: 'female', createdAt: DateTime(2026, 1, 1));
  final added = <({String patientId, String name, int bytes})>[];
  final deleted = <String>[];
  final Map<String, Uint8List> stored = {};

  @override
  Patient? getPatientById(String id) => id == patient.id ? patient : null;

  @override
  Future<bool> addModel3d(String patientId, File file, {String? displayName}) async {
    final bytes = await file.readAsBytes();
    final name = displayName ?? file.path;
    added.add((patientId: patientId, name: name, bytes: bytes.length));
    final path = uploadSucceeds ? '/api/v1/clinics/c1/files/${added.length}.stl' : '/local/$name';
    stored[path] = bytes;
    patient = patient.copyWith(modelPaths: [...patient.modelPaths, path], modelNames: {...patient.modelNames, path: name});
    notifyListeners();
    return uploadSucceeds;
  }

  @override
  Future<void> deleteModel3d(String patientId, String path) async {
    deleted.add(path);
    patient = patient.copyWith(
      modelPaths: patient.modelPaths.where((p) => p != path).toList(),
      modelNames: Map<String, String>.from(patient.modelNames)..remove(path),
    );
    notifyListeners();
  }

  @override
  Future<Uint8List> loadModel3dBytes(String path) async => stored[path] ?? (throw const FileSystemException('missing'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget app(FakePatients patients, {bool canModify = true, Future<File?> Function()? pick}) => MultiProvider(
      providers: [
        ChangeNotifierProvider<L10nProvider>.value(value: FakeL10n()),
        ChangeNotifierProvider<PermissionProvider>.value(value: FakePermissions(canModifyData: canModify)),
        ChangeNotifierProvider<PatientProvider>.value(value: patients),
      ],
      child: MaterialApp(home: Scaffold(body: PatientModelsTab(patientId: 'p1', pickFile: pick))),
    );

Future<void> pumpUntil(WidgetTester tester, bool Function() done, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end) && !done()) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'timed out waiting for the UI');
}

File writeTemp(Directory dir, String name, Uint8List bytes) => File('${dir.path}/$name')..writeAsBytesSync(bytes);

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('models_tab_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  testWidgets('an empty record shows the empty state and an enabled add button', (tester) async {
    await tester.pumpWidget(app(FakePatients()));
    expect(find.text('models3d_empty'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('models3d_add'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed, isNotNull);
  });

  testWidgets('adding a valid STL stores it under the right patient and lists it as saved on the server', (tester) async {
    await tester.runAsync(() async {
      final patients = FakePatients();
      final stl = writeTemp(temp, 'upper_jaw.stl', binaryStl(cubeTriangles(size: 8)));
      await tester.pumpWidget(app(patients, pick: () async => stl));

      await tester.tap(find.text('models3d_add'));
      await pumpUntil(tester, () => patients.added.isNotEmpty && find.text('upper_jaw.stl').evaluate().isNotEmpty);

      expect(patients.added.single.patientId, 'p1');
      expect(patients.added.single.name, 'upper_jaw.stl');
      expect(patients.added.single.bytes, stl.lengthSync());
      expect(find.text('models3d_on_server'), findsOneWidget);
      expect(find.text('models3d_added'), findsOneWidget, reason: 'success message');
    });
  });

  testWidgets('when the upload fails the model is still kept and marked as on this device only', (tester) async {
    await tester.runAsync(() async {
      final patients = FakePatients(uploadSucceeds: false);
      final stl = writeTemp(temp, 'scan.stl', binaryStl(cubeTriangles()));
      await tester.pumpWidget(app(patients, pick: () async => stl));
      await tester.tap(find.text('models3d_add'));
      await pumpUntil(tester, () => find.text('models3d_local_only').evaluate().isNotEmpty);
      expect(find.text('models3d_added_local'), findsOneWidget);
    });
  });

  testWidgets('a file that is not an STL is refused before it reaches the record', (tester) async {
    await tester.runAsync(() async {
      final patients = FakePatients();
      final notStl = writeTemp(temp, 'photo.stl', Uint8List.fromList(List.generate(500, (i) => i % 256))); // right extension, wrong content
      await tester.pumpWidget(app(patients, pick: () async => notStl));
      await tester.tap(find.text('models3d_add'));
      await pumpUntil(tester, () => find.text('models3d_invalid').evaluate().isNotEmpty);
      expect(patients.added, isEmpty);
      expect(patients.patient.modelPaths, isEmpty);
    });
  });

  testWidgets('cancelling the picker changes nothing', (tester) async {
    await tester.runAsync(() async {
      final patients = FakePatients();
      await tester.pumpWidget(app(patients, pick: () async => null));
      await tester.tap(find.text('models3d_add'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
      expect(patients.added, isEmpty);
      expect(find.text('models3d_empty'), findsOneWidget);
    });
  });

  testWidgets('without permission the add and delete controls are disabled', (tester) async {
    final patients = FakePatients()
      ..patient = Patient(id: 'p1', name: 'T', age: '1', sex: 'm', createdAt: DateTime(2026, 1, 1), modelPaths: const ['/local/a.stl'], modelNames: const {'/local/a.stl': 'a.stl'});
    await tester.pumpWidget(app(patients, canModify: false));
    expect(tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('models3d_add'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed, isNull);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.text('a.stl'), findsOneWidget, reason: 'viewing is still allowed');
  });

  testWidgets('deleting asks for confirmation and only then removes the model', (tester) async {
    final patients = FakePatients()
      ..patient = Patient(id: 'p1', name: 'T', age: '1', sex: 'm', createdAt: DateTime(2026, 1, 1), modelPaths: const ['/local/a.stl'], modelNames: const {'/local/a.stl': 'a.stl'});
    await tester.pumpWidget(app(patients));

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('models3d_delete_title'), findsOneWidget);
    await tester.tap(find.text('cancel'));
    await tester.pumpAndSettle();
    expect(patients.deleted, isEmpty);
    expect(find.text('a.stl'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('delete').last);
    await tester.pumpAndSettle();
    expect(patients.deleted, ['/local/a.stl']);
    expect(find.text('models3d_empty'), findsOneWidget);
  });

  testWidgets('tapping a model opens the 3D viewer with that model loaded', (tester) async {
    await tester.runAsync(() async {
      final patients = FakePatients();
      final stl = writeTemp(temp, 'molar.stl', binaryStl(cubeTriangles(size: 5)));
      await tester.pumpWidget(app(patients, pick: () async => stl));
      await tester.tap(find.text('models3d_add'));
      await pumpUntil(tester, () => find.text('molar.stl').evaluate().isNotEmpty);

      await tester.tap(find.text('molar.stl'));
      await pumpUntil(tester, () => find.byType(StlViewer).evaluate().isNotEmpty, ms: 6000);
      expect(find.byType(Model3dViewerScreen), findsOneWidget);
      expect(find.textContaining('12 triangles'), findsOneWidget);
      expect(find.textContaining('5.0 × 5.0 × 5.0'), findsOneWidget);
    });
  });

  testWidgets('the viewer shows a clear error and a retry when the model cannot be loaded', (tester) async {
    await tester.runAsync(() async {
      var attempts = 0;
      await tester.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider<L10nProvider>.value(value: FakeL10n())],
        child: MaterialApp(
          home: Model3dViewerScreen(
            title: 'broken.stl',
            loadBytes: () async {
              attempts++;
              if (attempts == 1) throw const FileSystemException('offline and not cached');
              return binaryStl(cubeTriangles());
            },
          ),
        ),
      ));
      await pumpUntil(tester, () => find.text('models3d_load_failed').evaluate().isNotEmpty);
      expect(find.textContaining('offline and not cached'), findsOneWidget);

      await tester.tap(find.text('retry'));
      await pumpUntil(tester, () => find.byType(StlViewer).evaluate().isNotEmpty, ms: 6000);
      expect(attempts, 2);
    });
  });

  testWidgets('the viewer rejects a corrupt file with the parser message instead of crashing', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider<L10nProvider>.value(value: FakeL10n())],
        child: MaterialApp(home: Model3dViewerScreen(title: 'bad.stl', loadBytes: () async => Uint8List.fromList(List.filled(300, 9)))),
      ));
      await pumpUntil(tester, () => find.text('models3d_load_failed').evaluate().isNotEmpty);
      expect(find.textContaining('Not a valid STL'), findsOneWidget);
      expect(find.byType(StlViewer), findsNothing);
    });
  });
}
