# -*- coding: utf-8 -*-
"""
Independent oracle for T1.3c (discount / shipping / tax arithmetic).
Re-implements the documented rules with Python Fractions (exact rational
arithmetic) and half-up rounding written separately from the Dart code.
Items use REAL PL1405-08 prices. Output: app/test/fixtures/t1_3c_totals.json
"""
import json, io, os
from fractions import Fraction
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

SRC = os.path.join(ROOT, "backend", "wordpress-plugin", "data", "catalog.iran-ettehad.PL1405-08.json")
OUT = os.path.join(ROOT, "app", "test", "fixtures", "t1_3c_totals.json")

def half_up(fr):  # Fraction -> int, ties away from zero (positive domain)
    n, d = fr.numerator, fr.denominator
    return (2 * n + d) // (2 * d)

def bps(tax):
    if tax is None: return 0
    t = max(0.0, min(100.0, float(tax)))
    # Dart: (t*100 + 1e-9).round() ; round() is half-away-from-zero. Python Fraction
    # version: floor(x + 1/2) on the exact decimal value of t*100 (we pass t as decimal string).
    return half_up(Fraction(str(t)) * 100)

def calc(items, discount_value, discount_type, tax_percent, shipping):
    subtotal = sum(max(0, q) * max(0, p) for q, p in items)
    dv = max(0, discount_value)
    if discount_type == "percent":
        pct = min(100, dv)
        discount = half_up(Fraction(subtotal * pct, 100))
    else:
        discount = min(dv, subtotal)
    sh = max(0, shipping)
    taxable = subtotal - discount + sh
    b = bps(tax_percent)
    tax = half_up(Fraction(taxable * b, 10000))
    return {"subtotal": subtotal, "discountAmount": discount, "taxable": taxable,
            "shipping": sh, "taxAmount": tax, "total": taxable + tax}

d = json.load(io.open(SRC, encoding="utf-8"))
P = {}
for c in d["categories"]:
    for v in c["variants"]:
        for k, val in v["prices"].items():
            if val is not None: P[f'{v["id"]}/{k}'] = val
# real prices used (printed for the record)
used = {k: P[k] for k in ["cap-2/heavy", "cap-2/light", "elbow90-4/welded_heavy", "elbow90-4/sch40", "tee-inch-8-4/sch40", "reducer-mm-4-2/sch40", "reducer-mm-4-2/welded_heavy"] if k in P}
print("real prices:", used)

S = []  # (name, items[(qty, price)], dv, dtype, tax, ship)
S.append(("single real line, no adjustments", [(1500, P["cap-2/heavy"])], 0, "amount", 0, 0))
S.append(("three real lines, no adjustments", [(10, P["cap-2/heavy"]), (5, P["cap-2/light"]), (7, P["elbow90-4/welded_heavy"])], 0, "amount", 0, 0))
S.append(("fixed discount 100000", [(1500, P["cap-2/heavy"])], 100000, "amount", 0, 0))
S.append(("fixed discount > subtotal clamps", [(1, P["cap-2/light"])], 10**12, "amount", 0, 0))
S.append(("negative fixed discount -> 0", [(1, P["cap-2/light"])], -500, "amount", 0, 0))
S.append(("10 percent discount", [(1500, P["cap-2/heavy"])], 10, "percent", 0, 0))
S.append(("10 percent on 1,790,000 = 179,000 (doc example)", [(1, 1790000)], 10, "percent", 0, 0))
S.append(("percent rounding half-up: 5% of 1,010 = 50.5 -> 51", [(1, 1010)], 5, "percent", 0, 0))
S.append(("percent > 100 clamps to 100", [(1, P["cap-2/light"])], 250, "percent", 0, 0))
S.append(("negative percent -> 0", [(1, P["cap-2/light"])], -10, "percent", 0, 0))
S.append(("unknown discount type behaves as amount", [(1, P["cap-2/light"])], 1000, "weird", 0, 0))
S.append(("tax 10 on subtotal-discount+shipping", [(1500, P["cap-2/heavy"])], 100000, "amount", 10, 50000))
S.append(("shipping without tax", [(1, P["elbow90-4/welded_heavy"])], 0, "amount", 0, 75000))
S.append(("negative shipping -> 0", [(1, P["elbow90-4/welded_heavy"])], 0, "amount", 0, -1))
S.append(("fractional tax 9.5", [(1500, P["cap-2/light"])], 0, "amount", 9.5, 0))
S.append(("tax percent with 3 decimals rounds to 2 (9.555 -> 9.56)", [(10000, 100)], 0, "amount", 9.555, 0))
S.append(("tax > 100 clamps", [(1, P["cap-2/light"])], 0, "amount", 150, 0))
S.append(("negative tax -> 0", [(1, P["cap-2/light"])], 0, "amount", -5, 0))
S.append(("tax half-cent rounds up: 5% of 1010 = 50.5 -> 51", [(1, 1010)], 0, "amount", 5, 0))
S.append(("negative qty ignored", [(-3, P["cap-2/heavy"]), (2, P["cap-2/heavy"])], 0, "amount", 0, 0))
S.append(("negative price ignored", [(1, -100), (1, P["cap-2/light"])], 0, "amount", 0, 0))
S.append(("empty items -> all zero", [], 500, "amount", 10, 5000))
S.append(("everything together (real prices)", [(1500, P["cap-2/heavy"]), (20, P["elbow90-4/welded_heavy"]), (300, P["cap-2/light"])], 7, "percent", 9.5, 1200000))
S.append(("discount 100% + tax 10 -> tax on shipping only", [(1500, P["cap-2/heavy"])], 100, "percent", 10, 100000))
S.append(("shipping taxed, discount not: tax base = sub-disc+ship", [(1, 999999)], 999999, "amount", 10, 1))
S.append(("big integers beyond 2^53", [(10**6, P["cap-2/heavy"])], 1, "percent", 10, 0))
S.append(("tax 0.01% on 50 = 0.005 toman -> rounds to 0", [(1, 50)], 0, "amount", 0.01, 0))
S.append(("tax 0.01% on 49 = 0.0049 toman -> 0", [(1, 49)], 0, "amount", 0.01, 0))
S.append(("tax 33.333 -> 33.33 bps", [(3, 333333)], 0, "amount", 33.333, 0))
S.append(("percent discount half-up 12.5% of 99 = 12.375 -> 12", [(1, 99)], 12, "percent", 0, 0))
S.append(("percent discount 50% of odd 101 = 50.5 -> 51", [(1, 101)], 50, "percent", 0, 0))

out = {"source": "catalog.iran-ettehad.PL1405-08.json", "prices_used": used, "scenarios": []}
for name, items, dv, dt, tax, ship in S:
    r = calc(items, dv, dt, tax, ship)
    out["scenarios"].append({"name": name, "items": [{"qty": q, "price": p} for q, p in items],
                             "discountValue": dv, "discountType": dt, "taxPercent": tax, "shipping": ship, "expected": r})
    print(f'{r["subtotal"]:>16} -{r["discountAmount"]:>10} +{r["shipping"]:>8} = {r["taxable"]:>16}  tax {r["taxAmount"]:>10}  total {r["total"]:>16}  | {name}')
io.open(OUT, "w", encoding="utf-8", newline="\n").write(json.dumps(out, ensure_ascii=False, indent=1))
print("written", OUT, "scenarios", len(out["scenarios"]))
