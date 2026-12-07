import { Construction, ShieldCheck } from "lucide-react";

interface GoldPlaceholderProps {
  title: string;
  description: string;
}

export default function GoldPlaceholder({ title, description }: GoldPlaceholderProps) {
  return (
    <div className="mx-auto max-w-3xl space-y-5">
      <div>
        <div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent">
          <ShieldCheck size={15} /> Falcon Gold
        </div>
        <h1 className="text-2xl font-extrabold">{title}</h1>
        <p className="mt-2 text-sm gold-muted leading-7">{description}</p>
      </div>
      <div className="gold-panel flex flex-col items-center px-6 py-14 text-center">
        <div className="gold-stat-icon mb-4"><Construction size={25} /></div>
        <h2 className="text-lg font-bold">هذه الشاشة ضمن خطة التنفيذ</h2>
        <p className="mt-2 max-w-xl text-sm gold-muted leading-7">
          لم يتم تفعيل العمليات في هذه الشاشة بعد. سنربطها بدورة مستندية وقيود مخزنية ووزنية قبل السماح بالحفظ أو الترحيل، حتى لا ينتج عنها رصيد غير صحيح.
        </p>
        <span className="mt-5 rounded-full border px-3 py-1 text-[11px] gold-accent" style={{ borderColor: "var(--gold-border)" }}>
          قيد التطوير والاختبار
        </span>
      </div>
    </div>
  );
}
