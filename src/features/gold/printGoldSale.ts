import { toast } from "sonner";
type Row=Record<string,any>;
const money=(v:unknown)=>Number(v??0).toLocaleString("en-US",{minimumFractionDigits:2,maximumFractionDigits:2});
const esc=(v:unknown)=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]!));
export function printGoldSale(sale:Row,shopName:string){
 if(sale.status!=="confirmed"){toast.error("يمكن طباعة الفاتورة بعد تأكيدها فقط.");return;}
 const win=window.open("","_blank");
 if(!win){toast.error("اسمح بفتح النوافذ المنبثقة لطباعة الفاتورة.");return;}
 win.opener=null;
 const currency=esc(sale.currency_code);
 const amount=(v:unknown)=>esc(money(v))+" "+currency;
 const payments:Record<string,string>={cash:"نقداً",bank_transfer:"تحويل بنكي",card:"بطاقة",other:"أخرى"};
 const rows=(sale.lines||[]).map((l:Row)=>"<tr><td>"+esc(l.item_name_snapshot)+"<small>"+esc(l.item_code_snapshot)+"</small></td><td>"+esc(l.karat_value)+"</td><td>"+esc(l.net_gold_weight)+"</td><td>"+amount(l.price_per_gram)+"</td><td>"+amount(l.gold_amount)+"</td><td>"+amount(l.labor_amount)+"</td><td>"+amount(l.stone_amount)+"</td><td>"+amount(l.discount_amount)+"</td><td>"+amount(l.tax_amount)+"</td><td>"+amount(l.line_total)+"</td></tr>").join("");
 const totals=[["قبل الخصم",sale.subtotal],["الخصم",sale.discount_amount],["الضريبة",sale.tax_amount],["الإجمالي",sale.total_amount],["المدفوع",sale.paid_amount],["المتبقي",sale.due_amount],["قيمة المرتجعات",sale.returned_amount]].map(([label,v])=>"<div><span>"+esc(label)+"</span><b>"+amount(v)+"</b></div>").join("");
 win.document.open();
 win.document.write(`<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>فاتورة ${esc(sale.invoice_number)}</title><style>@page{size:auto;margin:12mm}*{box-sizing:border-box}body{font:13px Arial,sans-serif;color:#171717;background:white;margin:0;padding:16px}h1{margin:0 0 8px;font-size:21px}header{border-bottom:2px solid #a88845;padding-bottom:12px}p{margin:5px 0}table{width:100%;border-collapse:collapse;margin:16px 0;font-size:11px}td,th{border:1px solid #ccc;padding:5px;text-align:right;overflow-wrap:anywhere}th{background:#f4f0e5}small{display:block;color:#555;margin-top:3px}section{max-width:380px;margin-inline-start:auto}section div{display:flex;justify-content:space-between;gap:12px;padding:5px;border-bottom:1px solid #ddd}button{padding:10px 18px;cursor:pointer;margin-bottom:12px}tr{break-inside:avoid}@media print{button{display:none}body{padding:0}} </style></head><body><button id="print" type="button">طباعة / حفظ PDF</button><header><h1>${esc(shopName)}</h1><b>فاتورة بيع ذهب — مؤكدة</b><p>رقم الفاتورة: <span dir="ltr">${esc(sale.invoice_number)}</span></p><p>التاريخ: ${esc(sale.sale_date)} · العميل: ${esc(sale.customer?.name||"عميل نقدي")}</p><p>العملة: ${currency}</p></header><table><thead><tr><th>القطعة</th><th>العيار</th><th>صافي جم</th><th>سعر الجرام</th><th>الذهب</th><th>المصنعية</th><th>الأحجار</th><th>الخصم</th><th>الضريبة</th><th>الإجمالي</th></tr></thead><tbody>${rows}</tbody></table><section>${totals}</section><p>طرق الدفع: ${(sale.payments||[]).filter((p:Row)=>p.status==="confirmed").map((p:Row)=>esc(payments[p.payment_method]||p.payment_method)+" "+amount(p.amount)).join(" · ")||"—"}</p><p>شكراً لتعاملكم معنا.</p></body></html>`);
 win.document.close();
 win.document.getElementById("print")?.addEventListener("click",()=>win.print());
 win.focus();
}
