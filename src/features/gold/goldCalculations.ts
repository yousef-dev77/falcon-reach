/**
 * Exact gold arithmetic helpers.
 *
 * Weight inputs are decimal grams with up to 3 fractional digits.
 * Per-gram prices/labour rates use up to 4 fractional digits.
 * Currency amounts use 2 fractional digits.
 * BigInt avoids binary floating-point drift in financial calculations.
 */

type DecimalInput = string | number;

function toScaled(value: DecimalInput, scale: number, field: string): bigint {
  const raw = String(value).trim();
  if (!/^\d+(?:\.\d+)?$/.test(raw)) {
    throw new Error(field + " يجب أن يكون رقماً عشرياً موجباً أو صفراً.");
  }

  const parts = raw.split(".");
  const whole = parts[0] || "0";
  const fraction = parts[1] || "";
  if (fraction.length > scale) {
    throw new Error(field + " يتجاوز عدد المنازل العشرية المسموح (" + scale + ").");
  }

  const factor = 10n ** BigInt(scale);
  const padded = (fraction + "0".repeat(scale)).slice(0, scale);
  return BigInt(whole) * factor + BigInt(padded || "0");
}

function roundDivide(numerator: bigint, denominator: bigint): bigint {
  if (denominator <= 0n) throw new Error("مقام العملية الحسابية غير صالح.");
  return (numerator + denominator / 2n) / denominator;
}

function fromScaled(value: bigint, scale: number): string {
  const factor = 10n ** BigInt(scale);
  const whole = value / factor;
  const fraction = (value % factor).toString().padStart(scale, "0");
  return whole.toString() + (scale > 0 ? "." + fraction : "");
}

export function calculateNetGoldWeight(grossWeight: DecimalInput, stoneWeight: DecimalInput): string {
  const gross = toScaled(grossWeight, 3, "الوزن الإجمالي");
  const stones = toScaled(stoneWeight, 3, "وزن الأحجار");
  if (stones > gross) throw new Error("وزن الأحجار لا يمكن أن يتجاوز الوزن الإجمالي.");
  return fromScaled(gross - stones, 3);
}

export function calculatePureGoldEquivalent(netWeight: DecimalInput, karatValue: number): string {
  if (!Number.isInteger(karatValue) || karatValue < 1 || karatValue > 24) {
    throw new Error("قيمة العيار غير صحيحة.");
  }
  const net = toScaled(netWeight, 3, "صافي الوزن");
  return fromScaled(roundDivide(net * BigInt(karatValue), 24n), 3);
}

export function sumGoldWeights(weights: DecimalInput[]): string {
  const total = weights.reduce((sum, value) => sum + toScaled(value, 3, "الوزن"), 0n);
  return fromScaled(total, 3);
}

export interface GoldQuoteInput {
  grossWeight: DecimalInput;
  stoneWeight: DecimalInput;
  karatPricePerGram: DecimalInput;
  laborMode: "per_gram" | "fixed_piece";
  laborValue: DecimalInput;
  stoneValue?: DecimalInput;
  discount?: DecimalInput;
  discountRatePercent?: DecimalInput;
  taxRatePercent?: DecimalInput;
}

export interface GoldQuoteResult {
  netGoldWeight: string;
  goldValue: string;
  laborValue: string;
  stoneValue: string;
  discount: string;
  subtotal: string;
  taxValue: string;
  total: string;
}

export function calculateGoldQuote(input: GoldQuoteInput): GoldQuoteResult {
  const netWeightMilli = toScaled(
    calculateNetGoldWeight(input.grossWeight, input.stoneWeight),
    3,
    "صافي الوزن"
  );
  const pricePerGramTenThousand = toScaled(input.karatPricePerGram, 4, "سعر الجرام");
  const laborInput = input.laborValue;
  const goldCents = roundDivide(netWeightMilli * pricePerGramTenThousand, 100000n);

  const laborCents = input.laborMode === "per_gram"
    ? roundDivide(netWeightMilli * toScaled(laborInput, 4, "المصنعية"), 100000n)
    : toScaled(laborInput, 2, "المصنعية");

  const stoneCents = toScaled(input.stoneValue ?? "0", 2, "قيمة الأحجار");
  const discountRate = input.discountRatePercent === undefined ? null : toScaled(input.discountRatePercent, 4, "نسبة الخصم");
  if (discountRate !== null && discountRate > 1000000n) throw new Error("نسبة الخصم يجب ألا تتجاوز 100%.");
  const discountCents = discountRate === null ? toScaled(input.discount ?? "0", 2, "الخصم") : roundDivide((goldCents + laborCents + stoneCents) * discountRate, 1000000n);
  const subtotalCents = goldCents + laborCents + stoneCents - discountCents;
  if (subtotalCents < 0n) throw new Error("الخصم لا يمكن أن يجعل إجمالي الفاتورة سالباً.");

  const taxRateTenThousand = toScaled(input.taxRatePercent ?? "0", 4, "نسبة الضريبة");
  if (taxRateTenThousand > 1000000n) throw new Error("نسبة الضريبة يجب ألا تتجاوز 100%.");
  const taxCents = roundDivide(subtotalCents * taxRateTenThousand, 1000000n);
  const totalCents = subtotalCents + taxCents;

  return {
    netGoldWeight: fromScaled(netWeightMilli, 3),
    goldValue: fromScaled(goldCents, 2),
    laborValue: fromScaled(laborCents, 2),
    stoneValue: fromScaled(stoneCents, 2),
    discount: fromScaled(discountCents, 2),
    subtotal: fromScaled(subtotalCents, 2),
    taxValue: fromScaled(taxCents, 2),
    total: fromScaled(totalCents, 2),
  };
}
