import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PaperPosition {
  PaperPosition({required this.symbol, required this.side, required this.qty, required this.entry, required this.time, this.exitPrice, this.closed=false});
  String symbol, side; double qty, entry; int time; double? exitPrice; bool closed;
  double pnl(double price)=> closed ? (side=='BUY'?(exitPrice!-entry):(entry-exitPrice!))*qty : (side=='BUY'?(price-entry):(entry-price))*qty;
  Map<String,dynamic> toJson()=>{'symbol':symbol,'side':side,'qty':qty,'entry':entry,'time':time,'exit':exitPrice,'closed':closed};
  static PaperPosition fromJson(Map<String,dynamic> j)=>PaperPosition(symbol:j['symbol'],side:j['side'],qty:(j['qty'] as num).toDouble(),entry:(j['entry'] as num).toDouble(),time:j['time'],exitPrice:(j['exit'] as num?)?.toDouble(),closed:j['closed']==true);
}

class TradingPanel extends StatefulWidget {
  const TradingPanel({super.key, required this.symbolLabel, required this.price});
  final String symbolLabel; final double price;
  @override State<TradingPanel> createState()=>_TradingPanelState();
}
class _TradingPanelState extends State<TradingPanel> {
  double balance=10000; List<PaperPosition> positions=[];
  final amountCtrl=TextEditingController(text:'100');
  String? msg;
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    final p=await SharedPreferences.getInstance();
    balance=p.getDouble('paper_balance')??10000;
    final raw=p.getString('paper_positions');
    if(raw!=null) positions=(jsonDecode(raw) as List).map((e)=>PaperPosition.fromJson(e)).toList();
    if(mounted) setState((){});
  }
  Future<void> _save() async {
    final p=await SharedPreferences.getInstance();
    await p.setDouble('paper_balance',balance);
    await p.setString('paper_positions',jsonEncode(positions.map((e)=>e.toJson()).toList()));
  }
  void _paper(String side){
    final amt=double.tryParse(amountCtrl.text)??0;
    if(amt<=0||amt>balance){setState(()=>msg='Amount balance er moddhe dao');return;}
    balance-=amt;
    positions.insert(0,PaperPosition(symbol:widget.symbolLabel,side:side,qty:amt/widget.price,entry:widget.price,time:DateTime.now().millisecondsSinceEpoch));
    _save(); setState(()=>msg='Demo $side opened');
  }
  void _close(PaperPosition pos){
    final invested=pos.qty*pos.entry;
    balance+=invested+pos.pnl(widget.price);
    pos.exitPrice=widget.price; pos.closed=true; _save(); setState(()=>msg='Demo closed P/L ${pos.pnl(widget.price).toStringAsFixed(2)}');
  }
  @override Widget build(BuildContext context){
    final openPnl=positions.where((p)=>!p.closed&&p.symbol==widget.symbolLabel).fold(0.0,(s,p)=>s+p.pnl(widget.price));
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('DEMO Paper Trading',style:TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
      const SizedBox(height:8),
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12)),child:Column(children:[
        Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('Virtual Balance\n\$${balance.toStringAsFixed(2)}'),Text('Open P/L\n${openPnl>=0?'+':''}\$${openPnl.toStringAsFixed(2)}',style:TextStyle(color:openPnl>=0?const Color(0xFF16C784):Colors.red,fontWeight:FontWeight.w800))]),
        const SizedBox(height:12),
        TextField(controller:amountCtrl,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount USD',border:OutlineInputBorder())),
        const SizedBox(height:12),
        Row(children:[Expanded(child:FilledButton(onPressed:()=>_paper('BUY'),style:FilledButton.styleFrom(backgroundColor:const Color(0xFF16C784)),child:const Text('DEMO BUY'))),const SizedBox(width:10),Expanded(child:FilledButton(onPressed:()=>_paper('SELL'),style:FilledButton.styleFrom(backgroundColor:const Color(0xFFEA3943)),child:const Text('DEMO SELL')))]),
        if(positions.isNotEmpty)...[const Divider(),for(final p in positions.take(10)) ListTile(dense:true,title:Text('${p.symbol} ${p.side} @ ${p.entry}'),subtitle:Text(p.closed?'Closed P/L \$${p.pnl(widget.price).toStringAsFixed(2)}':'Open'),trailing:p.closed?null:TextButton(onPressed:p.symbol==widget.symbolLabel?()=>_close(p):null,child:const Text('Close')))],
        TextButton(onPressed:(){balance=10000;positions.clear();_save();setState(()=>msg='Demo reset \$10000');},child:const Text('Reset Demo \$10000')),
      ])),
      if(msg!=null) Padding(padding:const EdgeInsets.only(top:12),child:Text(msg!,style:const TextStyle(color:const Color(0xFFF0B429)))),
    ]);
  }
}
