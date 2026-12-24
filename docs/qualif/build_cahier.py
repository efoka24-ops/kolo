# -*- coding: utf-8 -*-
"""Génère le cahier de test de qualification Kolo à partir du modèle Wholesale.

Usage : uv run --with openpyxl python build_cahier.py <modele.xlsx> <sortie.xlsx>
Le modèle fournit les styles (feuille « Tests fonctionnels BO » et « Recap ») ;
les cas viennent de cases.py. Le cahier Kolo lui-même peut servir de modèle pour le
régénérer (ses feuilles de phase sont alors remplacées) :
  uv run --with openpyxl python build_cahier.py "Cahier de test qualif Kolo.xlsx" "Cahier de test qualif Kolo.xlsx"
"""
import sys
from copy import copy
from pathlib import Path

from openpyxl import load_workbook
from openpyxl.formatting.rule import CellIsRule, FormulaRule
from openpyxl.styles import PatternFill
from openpyxl.worksheet.datavalidation import DataValidation

sys.path.insert(0, str(Path(__file__).parent))
from cases import PHASES  # noqa: E402

STATUSES = ["Not Done", "OK", "Cancel", "Failed"]
STATUS_FILLS = {"OK": "FF92D050", "Failed": "FFFF0000", "Cancel": "FFFFFF00", "Not Done": "FFE7E6E6"}
COLS = "ABCDEFGHIJ"


def style_of(cell):
    return {k: copy(getattr(cell, k)) for k in ("font", "fill", "border", "alignment", "number_format")}


def apply(cell, st):
    for k, v in st.items():
        setattr(cell, k, copy(v))


def est_height(values, widths):
    lines = 1
    for v, w in zip(values, widths):
        if not v:
            continue
        n = sum(max(1, -(-len(part) // max(int(w * 1.05), 1))) for part in str(v).split("\n"))
        lines = max(lines, n)
    return max(30, min(400, lines * 15.5 + 6))


def fill_sheet(ws, title, nominal, contre, counter, sec_st, row_st):
    for rng in list(ws.merged_cells.ranges):
        if rng.min_row >= 7:
            ws.unmerge_cells(str(rng))
    if ws.max_row >= 7:
        ws.delete_rows(7, ws.max_row - 6)
    ws.data_validations.dataValidation = []
    ws.conditional_formatting = type(ws.conditional_formatting)()
    ws.freeze_panes = "A7"
    ws["A1"] = f"Results Dashboard  {title}"
    ws["I6"] = "Critère d'acceptation (CDC v1.2)"
    ws["J6"] = "Réf. spec (spec.md)"
    widths = [ws.column_dimensions[c].width or 12 for c in COLS]

    def section(r, label):
        ws.cell(r, 1, label)
        for i, c in enumerate(COLS):
            apply(ws[f"{c}{r}"], sec_st[i])
        ws.merge_cells(f"A{r}:J{r}")
        ws.row_dimensions[r].height = 18.5

    def case_row(r, case):
        t, pre, steps, exp, cdc, ref = case
        proc = "\n".join(f"{i}- {s.strip()}" for i, s in enumerate(steps.split("|"), 1))
        vals = [f"TF-{counter[0]:03d}  {t}", "Not Done", pre, proc, exp, None, None, None, cdc, ref]
        counter[0] += 1
        for i, v in enumerate(vals):
            cell = ws.cell(r, i + 1, v)
            apply(cell, row_st[i])
        ws.row_dimensions[r].height = est_height(vals, widths)

    r = 7
    section(r, "Cas Nominaux")
    nom_start = r + 1
    for case in nominal:
        r += 1
        case_row(r, case)
    nom_end = r
    r += 1
    section(r, "Contre cas")
    con_start = r + 1
    for case in contre:
        r += 1
        case_row(r, case)
    con_end = r

    rng = f"B7:B{con_end}"
    ws["B2"] = f'=COUNTIF({rng},"Not Done")'
    ws["B3"] = f'=COUNTIF({rng},"OK")'
    ws["B4"] = f'=COUNTIF({rng},"Cancel")'
    ws["B5"] = f'=COUNTIF({rng},"Failed")'
    dv = DataValidation(type="list", formula1='"' + ",".join(STATUSES) + '"', allow_blank=True)
    dv.add(f"B{nom_start}:B{nom_end}")
    dv.add(f"B{con_start}:B{con_end}")
    ws.add_data_validation(dv)
    for s, color in STATUS_FILLS.items():
        f = PatternFill(start_color=color, end_color=color, fill_type="solid")
        ws.conditional_formatting.add(rng, CellIsRule(operator="equal", formula=[f'"{s}"'], fill=f))
    return (nom_start, nom_end), (con_start, con_end)


def main(template, output):
    wb = load_workbook(template)
    if "Tests fonctionnels BO" in wb.sheetnames:
        model = wb["Tests fonctionnels BO"]
        old_sheets = ["Tests fonctionnels BO", "Tests fonctionnels FO", "MOP"]
    else:
        # Régénération depuis le cahier Kolo : la première feuille de phase sert de modèle,
        # toutes les feuilles de phase sont refaites (aucun résultat n'est repris : vérifier avant).
        names = {name for name, *_ in PHASES}
        old_sheets = [n for n in wb.sheetnames if n in names or n.startswith("P")]
        for n in old_sheets:
            wb[n].title = "_old_" + n[:25]
        old_sheets = ["_old_" + n[:25] for n in old_sheets]
        model = wb[old_sheets[0]]
    sec_st = [style_of(model[f"{c}7"]) for c in COLS]
    row_st = [style_of(model[f"{c}8"]) for c in COLS]
    recap = wb["Recap"]
    rec_row = [style_of(recap[f"{c}5"]) for c in "ABCDEF"]
    rec_tot = [style_of(recap[f"{c}9"]) for c in "ABCDEF"]

    counter = [1]
    ranges = []
    for name, title, nominal, contre in PHASES:
        ws = wb.copy_worksheet(model)
        ws.title = name
        ranges.append((name, fill_sheet(ws, title, nominal, contre, counter, sec_st, row_st)))

    for old in old_sheets:
        if old in wb.sheetnames:
            del wb[old]

    # --- Recap
    recap["B2"] = "Tableau récapitulatif des tests de Kolo · caisse mobile"
    recap["A4"] = "Kolo · caisse mobile  Cahier de test de qualification du MVP"
    for row in recap.iter_rows(min_row=5, max_row=recap.max_row):
        for c in row:
            c.value = None
    r = 5
    for name, ((ns, ne), (cs, ce)) in ranges:
        for label, a, b in (("Cas Nominaux", ns, ne), ("Contre cas", cs, ce)):
            q = f"'{name}'"
            vals = [
                f'=IF(C{r}=0,"À compléter",IF(D{r}=C{r},"OK","Écart constaté"))',
                f"{name}  {label}",
                f'=COUNTA({q}!A{a}:A{b})-COUNTIF({q}!B{a}:B{b},"Not Done")-COUNTIF({q}!B{a}:B{b},"Cancel")',
                f'=COUNTIF({q}!B{a}:B{b},"OK")',
                f"=IF(C{r}>0,D{r}/C{r},0)",
                1,
            ]
            for i, v in enumerate(vals):
                cell = recap.cell(r, i + 1, v)
                apply(cell, rec_row[i])
            r += 1
    tot = r
    vals = [f'=IF(C{tot}=0,"À compléter",IF(D{tot}=C{tot},"OK","Écart constaté"))', "Total (toutes phases)",
            f"=SUM(C5:C{tot - 1})", f"=SUM(D5:D{tot - 1})", f"=IF(C{tot}>0,D{tot}/C{tot},0)", 1]
    for i, v in enumerate(vals):
        apply(recap.cell(tot, i + 1, v), rec_tot[i])
    # Couleur du verdict selon le résultat (au lieu du vert fixe du modèle)
    none = PatternFill(fill_type=None)
    for rr in range(5, tot + 1):
        recap.cell(rr, 1).fill = none
    for formula, color in (('$A5="OK"', "FF92D050"), ('$A5="Écart constaté"', "FFFF0000"), ('$A5="À compléter"', "FFE7E6E6")):
        recap.conditional_formatting.add(
            f"A5:A{tot}", FormulaRule(formula=[formula], fill=PatternFill(start_color=color, end_color=color, fill_type="solid")))
    recap.column_dimensions["B"].width = 50

    wb.active = 0
    wb.save(output)
    total = counter[0] - 1
    print(f"{output} : {total} cas sur {len(PHASES)} feuilles")
    for name, ((ns, ne), (cs, ce)) in ranges:
        print(f"  {name:32s} nominaux {ne - ns + 1:3d}  contre-cas {ce - cs + 1:3d}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
