import { FormEvent, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Building2, Loader2, MapPin, Plus, ShieldCheck, Warehouse } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";

const LOCATION_TYPES: Record<string, string> = {
  safe: "خزنة", showcase: "واجهة عرض", workshop: "ورشة", repair: "صيانة", other: "أخرى",
};

export default function GoldLocations() {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [type, setType] = useState("safe");
  const [notes, setNotes] = useState("");
  const [showForm, setShowForm] = useState(false);
  const [errorText, setErrorText] = useState("");

  const locations = useQuery({
    queryKey: ["gold-locations", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_locations")
        .select("id,location_code,name,location_type,is_active,notes,created_at")
        .eq("branch_id", activeBranch!.id)
        .order("created_at", { ascending: false });
      if (error) throw error;
      return data || [];
    },
  });

  const create = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      const { data, error } = await (supabase as any).from("gold_locations")
        .insert({
          branch_id: activeBranch.id,
          location_code: code.trim(),
          name: name.trim(),
          location_type: type,
          notes: notes.trim() || null,
        })
        .select("id")
        .single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await qc.invalidateQueries({ queryKey: ["gold-locations", activeBranch?.id] });
      toast.success("تم إنشاء موقع التخزين.");
      setCode(""); setName(""); setType("safe"); setNotes("");
      setShowForm(false); setErrorText("");
    },
    onError: (error: Error) => {
      setErrorText(error.message);
      toast.error(error.message);
    },
  });

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault(); setErrorText(""); create.mutate();
  };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><MapPin className="mx-auto gold-accent" size={26}/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة خزائنه ومواقعه.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Building2 size={15}/> إدارة مواقع التخزين</div><h1 className="text-2xl font-extrabold">الأماكن والخزائن</h1><p className="mt-1 text-sm gold-muted">تعريف الخزائن وواجهات العرض والورش التابعة للفرع.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowForm(!showForm);setErrorText("");}}><Plus size={16}/> {showForm ? "إغلاق" : "إضافة موقع"}</button></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي المواقع</div><div className="mt-2 text-2xl font-extrabold">{locations.data?.length ?? "—"}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">المواقع النشطة</div><div className="mt-2 text-2xl font-extrabold">{locations.data?.filter((x: any) => x.is_active).length ?? "—"}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">الفرع</div><div className="mt-2 text-lg font-bold">{activeBranch.name}</div></div></div>

    {showForm && <section className="gold-panel p-5"><div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><Warehouse size={20}/></div><div><h2 className="font-bold">موقع تخزين جديد</h2><p className="mt-1 text-xs gold-muted">يجب أن يكون رمز الموقع فريداً داخل الفرع.</p></div></div><form onSubmit={submit} className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4"><label className="gold-field">رمز الموقع *<input className="gold-form-input" value={code} onChange={e => setCode(e.target.value)} maxLength={40} required placeholder="SAFE-01"/></label><label className="gold-field">اسم الموقع *<input className="gold-form-input" value={name} onChange={e => setName(e.target.value)} maxLength={120} required placeholder="الخزنة الرئيسية"/></label><label className="gold-field">نوع الموقع<select className="gold-form-input" value={type} onChange={e => setType(e.target.value)}><option value="safe">خزنة</option><option value="showcase">واجهة عرض</option><option value="workshop">ورشة</option><option value="repair">صيانة</option><option value="other">أخرى</option></select></label><label className="gold-field">ملاحظات<input className="gold-form-input" value={notes} onChange={e => setNotes(e.target.value)} placeholder="اختياري"/></label>{errorText && <div className="sm:col-span-2 xl:col-span-4 rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{errorText}</div>}<div className="sm:col-span-2 xl:col-span-4 flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={create.isPending}>{create.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ الموقع</button></div></form></section>}

    <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h2 className="font-bold">مواقع التخزين المسجلة</h2><p className="mt-1 text-xs gold-muted">جميع المواقع المعروضة تخص الفرع الحالي فقط.</p></div>{locations.isLoading ? <div className="p-10 text-center text-sm gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل المواقع...</div> : locations.isError ? <div className="p-5 text-sm text-red-600">تعذر تحميل المواقع: {(locations.error as Error).message}</div> : !locations.data?.length ? <div className="p-12 text-center"><Warehouse size={26} className="mx-auto gold-accent"/><h3 className="mt-3 font-bold">لا توجد مواقع بعد</h3><p className="mt-1 text-xs gold-muted">أنشئ الخزنة أو واجهة العرض الأولى.</p></div> : <div className="grid grid-cols-1 gap-3 p-4 sm:grid-cols-2 xl:grid-cols-3">{locations.data.map((location: any) => <div key={location.id} className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}><div className="flex items-start justify-between gap-2"><div className="gold-stat-icon"><Warehouse size={19}/></div><span className="rounded-full border px-2 py-1 text-[10px]" style={{borderColor:"var(--gold-border)"}}>{location.is_active ? "نشط" : "غير نشط"}</span></div><h3 className="mt-3 font-bold">{location.name}</h3><div className="mt-1 text-xs gold-muted">{location.location_code} · {LOCATION_TYPES[location.location_type] || location.location_type}</div>{location.notes && <p className="mt-3 text-xs gold-muted leading-6">{location.notes}</p>}</div>)}</div>}<div className="border-t px-4 py-3 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}><ShieldCheck size={12} className="ml-1 inline"/> لا يمكن حذف موقع مرتبط بقطع ذهبية؛ يتم تعطيله أو نقله بعد اعتماد حركة المخزون.</div></section>
  </div>;
}
