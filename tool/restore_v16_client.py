from pathlib import Path
# One-time restoration of the previously implemented v1.6 client from the v1.5.2 checkpoint.
def edit(name,old,new):
 p=Path(name);s=p.read_text();assert old in s,(name,old[:60]);p.write_text(s.replace(old,new,1))
edit('pubspec.yaml','version: 1.5.2+9','version: 1.6.0+10')
p=Path('tool/build/verify_apk.py');s=p.read_text().replace("versionCode='9'","versionCode='10'").replace('1.5.2','1.6.0').replace("'version_code': 9","'version_code': 10");p.write_text(s)
edit('lib/main.dart',"import 'shared_store.dart';","import 'shared_store.dart';\nimport 'payment_proof.dart';\nimport 'agent_report.dart';\nimport 'report_design.dart';\npart 'agent_reports_page.dart';")
edit('lib/main.dart',"        Field.select('account', 'Payment received into', {","""        if(isAgent) Field.select('transaction_location_id','Transaction location',{'':'Select location',for(final loc in l.rows(db['transaction_locations']??[]))loc['id']:loc['district_name']},''),
        Field.select('account', 'Payment received into', {""")
edit('lib/main.dart',"""      (v) => store.post({
        'type': 'sale',
        'location': sellingLocation,
        'lines': cart,
        ...v,
      }),""","""      (v) {
        if(isAgent && (v['transaction_location_id']??'').isEmpty)throw const FormatException('Choose the transaction location. Add locations through your owner or accountant.');
        return store.post({'type':'sale','location':sellingLocation,'lines':cart,...v});
      },
      savePaymentProof:isAgent?(store as SharedBusinessStore).savePaymentProof:null,""")
edit('lib/main.dart',"    Map<String, String>? productPrices,\n  }) => Navigator.push<Json>","    Map<String, String>? productPrices,\n    Future<String> Function(Uint8List)? savePaymentProof,\n  }) => Navigator.push<Json>")
edit('lib/main.dart','        productPrices: productPrices,','        productPrices: productPrices,\n        savePaymentProof:savePaymentProof,')
edit('lib/main.dart','      ReceiptArtwork(event: current),',"""      ReceiptArtwork(event: current),
      if((current['payment_proof_path']??'').toString().isNotEmpty && store is SharedBusinessStore)
        action('View payment proof',Icons.photo_outlined,()=>attempt(()async{
          final shared=store as SharedBusinessStore,api=shared.session.api;
          if(api is! SupabaseAccountApi)throw const FormatException('Reconnect to view the payment photo.');
          final bytes=await PaymentProofs.read(api.client,shared.vault,current['payment_proof_path']);
          if(!mounted)return;
          await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>Scaffold(appBar:AppBar(title:const Text('Payment proof')),body:Center(child:InteractiveViewer(maxScale:5,child:Image.memory(bytes))))));
        })),""")
edit('lib/delivery_page.dart',"    section('Your workspace'),","    section('Your workspace'),\n    action('Reports',Icons.assessment_outlined,()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>AgentReportsPage(store:store as SharedBusinessStore)))),")
edit('lib/storage.dart',"  static Future<String?> load()", "  static Future<Uint8List?> capturePaymentProof()=>channel.invokeMethod<Uint8List>('capturePaymentProof');\n  static Future<String?> load()")
edit('lib/shared_store.dart',"import 'dart:io';","import 'dart:io';\nimport 'dart:typed_data';\nimport 'payment_proof.dart';")
edit('lib/shared_store.dart','  SupabaseSharedApi(this.client);','  final SecureVault proofVault;\n  SupabaseSharedApi(this.client,{SecureVault? proofVault}):proofVault=proofVault??AndroidVault();')
edit('lib/shared_store.dart',"""  Future<CloudRow> send(String business, String id, CloudRow body) => _call(
    'integrity_command',
    {'p_business_id': business, 'p_operation_id': id, 'p_body': body},
  );""","""  Future<CloudRow> send(String business,String id,CloudRow body) async {
    final path=body['payload']?['payment_proof_path'] as String?;
    if(path!=null&&path.isNotEmpty){
      if(!path.startsWith('$business/${client.auth.currentUser?.id}/'))throw const SyncFailure('Payment photo belongs to another account.',rejected:true);
      try{await PaymentProofs.upload(client,proofVault,path);}catch(_){throw const SyncFailure('Payment photo upload pending. Keep the app open with internet to retry.');}
    }
    return _call('integrity_command',{'p_business_id':business,'p_operation_id':id,'p_body':body});
  }""")
edit('lib/shared_store.dart','  CloudRow _agentSale(CloudRow d, CloudRow input) {',"""  Future<String> savePaymentProof(Uint8List bytes) async {
    l.check(active,'Your account needs verification.');
    final path='$business/$user/${operationId()}.jpg';await PaymentProofs.save(vault,path,bytes);return path;
  }
  CloudRow _agentSale(CloudRow d, CloudRow input) {""")
edit('lib/shared_store.dart',"    final available = d['available'] as Map;","""    if(d['report_version']==1){
      final district=l.rows(d['transaction_locations']??[]).where((x)=>x['id']==input['transaction_location_id']).firstOrNull;
      l.check(district!=null,'Choose the transaction location.');input['transaction_location_name']=district!['district_name'];
      if(['bank','airtel','mpamba'].contains(input['account']))l.check((input['payment_proof_path']??'').toString().startsWith('$business/$user/'),'Take a payment proof photo.');
    }
    final available = d['available'] as Map;""")
edit('lib/entry.dart','  final Map<String, String>? productPrices;','  final Map<String, String>? productPrices;\n  final Future<String> Function(Uint8List)? savePaymentProof;')
edit('lib/entry.dart','    this.productPrices,','    this.productPrices,\n    this.savePaymentProof,')
edit('lib/entry.dart','  bool saving = false;','''  bool saving = false,takingPhoto=false;
  String? proofPath;Uint8List? proofBytes;
  bool get needsProof=>widget.savePaymentProof!=null&&['bank','airtel','mpamba'].contains(selected['account']);''')
edit('lib/entry.dart','    if (saving || !form.currentState!.validate()) return;',"""    if(saving||takingPhoto||!form.currentState!.validate())return;
    if(needsProof&&proofPath==null){setState(()=>error='Take a payment proof photo.');return;}""")
edit('lib/entry.dart','        ...selected,',"        ...selected,\n        if(needsProof)'payment_proof_path':proofPath!,")
edit('lib/entry.dart','  Widget fieldInput(Field f)',"""  Future<void> captureProof()async{
    setState((){takingPhoto=true;error=null;});
    try{final bytes=await DeviceFiles.capturePaymentProof();if(bytes==null)return;
      final path=await widget.savePaymentProof!(bytes);if(mounted)setState((){proofPath=path;proofBytes=bytes;});
    }catch(e){if(mounted)setState(()=>error=errorText(e));}finally{if(mounted)setState(()=>takingPhoto=false);}
  }
  Widget proofInput()=>Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Payment proof photo · required',style:TextStyle(fontWeight:FontWeight.w800)),const SizedBox(height:8),const Text('Take a clear photo of the payment confirmation. Your owner and accountant can view it.'),
    if(proofBytes!=null)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Image.memory(proofBytes!,height:160)),
    OutlinedButton.icon(onPressed:takingPhoto||saving?null:captureProof,icon:const Icon(Icons.camera_alt_outlined),label:Text(takingPhoto?'Opening camera…':proofBytes==null?'Take photo':'Retake photo'))
  ])));
  Widget fieldInput(Field f)""")
p=Path('lib/entry.dart');s=p.read_text().replace('canPop: !saving','canPop: !saving && !takingPhoto');p.write_text(s)
