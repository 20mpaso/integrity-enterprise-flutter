import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/storage.dart';
import 'package:integrity_flutter/ledger.dart' as l;
import 'cash_reports_v161_test.dart' show openCash,CashRemote;
import 'cloud_auth_test.dart' show MemoryVault;
Future<void> waitReports(WidgetTester t)async {
 for(var i=0;i<300;i++){await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10)));await t.pump();if(find.text('Preparing report…').evaluate().isEmpty)break;}
 await t.pumpAndSettle();
}
void main(){
 testWidgets('cash and manager report layouts at phone width', (t) async {
  t.view.physicalSize=const Size(390,844);t.view.devicePixelRatio=1;addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
  for(final entry in {'Manrope':'assets/fonts/Manrope.ttf','Roboto':'${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf','MaterialIcons':'${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'}.entries){await (FontLoader(entry.key)..addFont(Future.value(ByteData.sublistView(File(entry.value).readAsBytesSync())))).load();}
  final key=GlobalKey();
  Future<void> capture(String name) async {expect(t.takeException(),isNull);await t.runAsync(()async{final image=await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio:2);final bytes=await image.toByteData(format:ui.ImageByteFormat.png);Directory('validation/screenshots/v1.7').createSync(recursive:true);File('validation/screenshots/v1.7/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());image.dispose();});}
  final (s,agent)=await openCash(MemoryVault(),CashRemote());
  await t.pumpWidget(RepaintBoundary(key:key,child:IntegrityApp(store:agent)));await t.pumpAndSettle();await t.tap(find.text('More').last);await t.pumpAndSettle();await t.tap(find.text('Send Cash in Hand'));await t.pumpAndSettle();await capture('01-send-cash');
  await t.pumpWidget(const SizedBox());agent.dispose();s.dispose();
  final manager=BusinessStore();manager.db['agents']=[{'id':'a','name':'Cephas Maxwell'},{'id':'b','name':'Grace Banda'}];manager.db['report_stock']=<Map<String,dynamic>>[];manager.db['report_cash']=<Map<String,dynamic>>[];
  manager.db['report_accounts']=<Map<String,dynamic>>[];
  await t.pumpWidget(RepaintBoundary(key:key,child:IntegrityApp(store:manager)));await t.pumpAndSettle();await t.tap(find.text('More').last);await t.pumpAndSettle();await t.scrollUntilVisible(find.text('Reports'),300);await t.tap(find.text('Reports'));await t.pumpAndSettle();await waitReports(t);
  await t.tap(find.text('Monthly'));await t.pumpAndSettle();expect(find.text('Weekly'),findsOneWidget);expect(find.text('Yearly'),findsOneWidget);await t.tap(find.text('Yearly'));await t.pumpAndSettle();await waitReports(t);expect(find.text('${l.day().substring(0,4)}-01-01 — ${l.day().substring(0,4)}-12-31'),findsOneWidget);await capture('02-manager-report');
  await t.scrollUntilVisible(find.text('Agent summary'),400);await t.pumpAndSettle();await waitReports(t);await t.scrollUntilVisible(find.text('Cephas Maxwell'),200,maxScrolls:30);await t.pumpAndSettle();await capture('03-agent-summary');
  await t.tap(find.text('Cephas Maxwell').first);await t.pumpAndSettle();await t.tap(find.text('Grace Banda').last);await t.pumpAndSettle();await waitReports(t);expect(find.byWidgetPredicate((w)=>w is ReportArtwork && w.report.agent=='Grace Banda',skipOffstage:false),findsOneWidget);expect(t.takeException(),isNull);
  await t.pumpWidget(const SizedBox());manager.dispose();
 });
}
