/**
 * generateAuditMemo.ts
 *
 * Pulls all engagement data (planning → completion) and generates
 * a downloadable audit planning & summary memo as PDF or Excel.
 *
 * Used by external reviewers (FRC, ICAEW, other firms) to assess
 * whether audit work complies with ISA standards.
 */

import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'
import * as XLSX from 'xlsx'

// ---- Types for fetched data ----

interface EngagementData {
  engagement: any
  stakeholders: any[]
  acceptance: any[]
  materiality: any
  planningMemo: any
  risks: any[]
  areas: any[]
  tbLines: any[]
  procedures: any[]
  controls: any[]
  controlTests: any[]
  substantiveTests: any[]
  samples: any[]
  sampleItems: any[]
  misstatements: any[]
  misstatementSummary: any
  completionItems: any[]
  tcwg: any[]
  conclusions: any[]
}

// ---- Fetch all engagement data ----

export async function fetchAllEngagementData(engagementId: number): Promise<EngagementData> {
  const q = (table: string) => (supabase.from as any)(table)

  const [
    engRes, stakRes, accRes, matRes, memoRes,
    riskRes, areaRes, tbRes, procRes,
    ctrlRes, ctrlTestRes, subTestRes,
    sampleRes, sampleItemRes,
    missRes, missSumRes,
    compRes, tcwgRes, conclRes,
  ] = await Promise.all([
    supabase.from('engagements').select('*').eq('id', engagementId).single(),
    q('stakeholders').select('*').eq('engagement_id', engagementId),
    supabase.from('engagement_acceptance').select('*').eq('engagement_id', engagementId).order('sort'),
    supabase.from('engagement_materiality').select('*').eq('engagement_id', engagementId).maybeSingle(),
    supabase.from('engagement_planning_memo').select('*').eq('engagement_id', engagementId).maybeSingle(),
    q('engagement_risks').select('*').eq('engagement_id', engagementId),
    supabase.from('engagement_areas').select('*').eq('engagement_id', engagementId),
    q('tb_lines').select('*, import:tb_imports!tb_lines_import_id_fkey(*)').eq('engagement_id', engagementId),
    q('library_procedures').select('*'),
    q('engagement_controls').select('*').eq('engagement_id', engagementId),
    q('control_tests').select('*').eq('engagement_id', engagementId),
    q('substantive_tests').select('*').eq('engagement_id', engagementId),
    q('engagement_samples').select('*').eq('engagement_id', engagementId),
    q('sample_items').select('*').eq('engagement_id', engagementId),
    supabase.from('engagement_misstatements').select('*').eq('engagement_id', engagementId),
    q('engagement_misstatement_summary').select('*').eq('engagement_id', engagementId).maybeSingle(),
    q('engagement_completion').select('*, item:library_completion_items!engagement_completion_item_id_fkey(*)').eq('engagement_id', engagementId),
    q('engagement_tcwg').select('*').eq('engagement_id', engagementId),
    q('area_conclusions').select('*').eq('engagement_id', engagementId),
  ])

  return {
    engagement: engRes.data,
    stakeholders: stakRes.data ?? [],
    acceptance: accRes.data ?? [],
    materiality: matRes.data,
    planningMemo: memoRes.data,
    risks: riskRes.data ?? [],
    areas: areaRes.data ?? [],
    tbLines: tbRes.data ?? [],
    procedures: procRes.data ?? [],
    controls: ctrlRes.data ?? [],
    controlTests: ctrlTestRes.data ?? [],
    substantiveTests: subTestRes.data ?? [],
    samples: sampleRes.data ?? [],
    sampleItems: sampleItemRes.data ?? [],
    misstatements: missRes.data ?? [],
    misstatementSummary: missSumRes.data,
    completionItems: compRes.data ?? [],
    tcwg: tcwgRes.data ?? [],
    conclusions: conclRes.data ?? [],
  }
}

// ---- Format helpers ----

function fmt(n: number | null | undefined): string {
  if (n == null) return '—'
  return `£${n.toLocaleString('en-GB')}`
}

function fmtDate(d: string | null | undefined): string {
  if (!d) return '—'
  return new Date(d).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

function areaName(code: string): string {
  return AREA_NAMES[code] ?? code
}

// ---- Generate PDF (opens print dialog) ----

export function generatePDF(data: EngagementData) {
  const e = data.engagement
  const mat = data.materiality
  const memo = data.planningMemo
  const overall = mat ? Math.round(mat.benchmark_amount * (mat.percentage / 100)) : 0
  const pm = mat ? Math.round(overall * (mat.pm_percentage / 100)) : 0
  const trivial = mat ? Math.round(overall * (mat.trivial_percentage / 100)) : 0

  // Group risks by area
  const risksByArea: Record<string, any[]> = {}
  data.risks.forEach((r: any) => {
    const key = r.area_code ?? 'Unknown'
    ;(risksByArea[key] ??= []).push(r)
  })

  // Group conclusions
  const conclusionsByArea: Record<string, any> = {}
  data.conclusions.forEach((c: any) => { conclusionsByArea[c.area_code] = c })

  // Misstatement totals
  const totalMiss = data.misstatements.reduce((sum: number, m: any) => sum + Math.abs((m.amount_dr ?? 0) - (m.amount_cr ?? 0)), 0)

  const html = `<!DOCTYPE html>
<html><head>
<meta charset="utf-8">
<title>Audit Planning & Summary Memo — ${e?.client_name ?? 'Engagement'}</title>
<style>
  @media print { @page { margin: 20mm 15mm; size: A4; } }
  * { box-sizing: border-box; }
  body { font-family: 'Segoe UI', system-ui, -apple-system, sans-serif; font-size: 11pt; line-height: 1.5; color: #1a1a2e; max-width: 210mm; margin: 0 auto; padding: 20px; }
  h1 { font-size: 20pt; color: #00a862; margin-bottom: 4px; border-bottom: 3px solid #00a862; padding-bottom: 8px; }
  h2 { font-size: 14pt; color: #00a862; margin-top: 28px; margin-bottom: 8px; border-bottom: 1px solid #ddd; padding-bottom: 4px; }
  h3 { font-size: 12pt; color: #333; margin-top: 16px; margin-bottom: 6px; }
  .subtitle { color: #666; font-size: 12pt; margin-bottom: 20px; }
  .meta-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 8px 24px; margin-bottom: 16px; }
  .meta-label { font-weight: 600; color: #555; font-size: 10pt; }
  .meta-value { font-size: 10pt; }
  table { border-collapse: collapse; width: 100%; margin: 8px 0 16px; font-size: 10pt; }
  th { background: #f1f5f9; text-align: left; padding: 6px 10px; border: 1px solid #ddd; font-weight: 600; font-size: 9pt; text-transform: uppercase; color: #555; }
  td { padding: 5px 10px; border: 1px solid #ddd; vertical-align: top; }
  .summary-cards { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; margin: 12px 0; }
  .summary-card { border: 1px solid #ddd; border-radius: 6px; padding: 12px; text-align: center; }
  .summary-card .value { font-size: 18pt; font-weight: 700; color: #00a862; }
  .summary-card .label { font-size: 9pt; color: #666; text-transform: uppercase; }
  .badge { display: inline-block; padding: 2px 8px; border-radius: 4px; font-size: 9pt; font-weight: 600; }
  .badge-green { background: #dcfce7; color: #16a34a; }
  .badge-blue { background: #dbeafe; color: #2563eb; }
  .badge-amber { background: #fef3c7; color: #d97706; }
  .badge-red { background: #fee2e2; color: #dc2626; }
  .badge-gray { background: #f1f5f9; color: #64748b; }
  .section-note { font-style: italic; color: #666; font-size: 10pt; margin: 4px 0 8px; }
  .footer { margin-top: 32px; padding-top: 12px; border-top: 2px solid #00a862; font-size: 9pt; color: #888; text-align: center; }
  .page-break { page-break-before: always; }
</style>
</head><body>

<!-- 1. ENGAGEMENT OVERVIEW -->
<h1>Audit Planning & Summary Memo</h1>
<p class="subtitle">${e?.client_name ?? '—'} — Year ended ${fmtDate(e?.year_end)}</p>

<div class="meta-grid">
  <div><span class="meta-label">Entity type:</span> <span class="meta-value">${e?.entity_type ?? '—'}</span></div>
  <div><span class="meta-label">Audit type:</span> <span class="meta-value">${e?.audit_type ?? '—'}</span></div>
  <div><span class="meta-label">Status:</span> <span class="meta-value">${e?.status ?? '—'}</span></div>
  <div><span class="meta-label">Engagement ref:</span> <span class="meta-value">${e?.id ?? '—'}</span></div>
</div>

${data.stakeholders.length > 0 ? `
<h3>Engagement team</h3>
<table>
  <tr><th>Name</th><th>Role</th><th>Side</th></tr>
  ${data.stakeholders.map((s: any) => `<tr><td>${s.name}</td><td>${s.role}</td><td>${s.side}</td></tr>`).join('')}
</table>` : ''}

${data.acceptance.length > 0 ? `
<h3>Acceptance & continuance</h3>
<table>
  <tr><th>Category</th><th>Question</th><th>Response</th><th>Comments</th></tr>
  ${data.acceptance.map((a: any) => `<tr><td>${a.category ?? '—'}</td><td>${a.question ?? '—'}</td><td><span class="badge ${a.response === 'Yes' ? 'badge-green' : a.response === 'No' ? 'badge-red' : 'badge-gray'}">${a.response ?? '—'}</span></td><td>${a.comments ?? ''}</td></tr>`).join('')}
</table>` : ''}

<!-- 2. MATERIALITY -->
<h2>2. Materiality (ISA 320)</h2>
${mat ? `
<div class="summary-cards">
  <div class="summary-card"><div class="value">${fmt(overall)}</div><div class="label">Overall materiality</div></div>
  <div class="summary-card"><div class="value">${fmt(pm)}</div><div class="label">Performance materiality</div></div>
  <div class="summary-card"><div class="value">${fmt(trivial)}</div><div class="label">Trivial threshold</div></div>
</div>
<div class="meta-grid">
  <div><span class="meta-label">Benchmark:</span> <span class="meta-value">${mat.benchmark} — ${fmt(mat.benchmark_amount)}</span></div>
  <div><span class="meta-label">% applied:</span> <span class="meta-value">${mat.percentage}%</span></div>
  <div><span class="meta-label">PM %:</span> <span class="meta-value">${mat.pm_percentage}% of overall</span></div>
  <div><span class="meta-label">Trivial %:</span> <span class="meta-value">${mat.trivial_percentage}% of overall</span></div>
  <div><span class="meta-label">Prior year overall:</span> <span class="meta-value">${mat.prior_year_overall ? fmt(mat.prior_year_overall) : '—'}</span></div>
  ${mat.specific_materiality ? `<div><span class="meta-label">Specific materiality:</span> <span class="meta-value">${fmt(mat.specific_materiality)}</span></div>` : ''}
</div>
${mat.rationale ? `<p><strong>Rationale:</strong> ${mat.rationale}</p>` : ''}
${mat.specific_materiality_items ? `<p><strong>Items subject to specific materiality:</strong> ${mat.specific_materiality_items}</p>` : ''}
` : '<p class="section-note">Materiality not yet determined.</p>'}

<!-- 3. PLANNING MEMO (ISA 300) -->
<h2 class="page-break">3. Planning memo (ISA 300)</h2>
${memo ? `
<div class="meta-grid">
  <div><span class="meta-label">Status:</span> <span class="meta-value"><span class="badge ${memo.status === 'Partner approved' ? 'badge-green' : 'badge-blue'}">${memo.status}</span></span></div>
  ${memo.approved_at ? `<div><span class="meta-label">Approved:</span> <span class="meta-value">${fmtDate(memo.approved_at)}</span></div>` : ''}
</div>
${[
  { key: 'overall_strategy', label: 'Overall audit strategy' },
  { key: 'key_risks_summary', label: 'Key risks and significant matters' },
  { key: 'industry_considerations', label: 'Industry considerations' },
  { key: 'regulatory_considerations', label: 'Regulatory considerations' },
  { key: 'group_considerations', label: 'Group audit considerations' },
  { key: 'going_concern_indicators', label: 'Going concern indicators (ISA 570)' },
  { key: 'fraud_risk_factors', label: 'Fraud risk factors (ISA 240)' },
  { key: 'team_and_expertise', label: 'Team and expertise' },
  { key: 'timing_considerations', label: 'Timing' },
  { key: 'technology_tools', label: 'Technology and tools' },
  { key: 'additional_matters', label: 'Additional matters' },
].map(s => memo[s.key] ? `<h3>${s.label}</h3><p>${memo[s.key]}</p>` : '').join('')}
` : '<p class="section-note">Planning memo not yet created.</p>'}

<!-- 4. RISK ASSESSMENT SUMMARY -->
<h2 class="page-break">4. Risk assessment summary (ISA 315)</h2>
${Object.keys(risksByArea).length > 0 ? `
<table>
  <tr><th>Area</th><th>Risk</th><th>Inherent risk</th><th>Control risk</th><th>Response</th><th>Status</th></tr>
  ${Object.entries(risksByArea).map(([area, risks]) =>
    risks.map((r: any, i: number) =>
      `<tr>${i === 0 ? `<td rowspan="${risks.length}" style="font-weight:600">${areaName(area)}</td>` : ''}<td>${r.title ?? r.risk_id ?? '—'}</td><td><span class="badge ${r.inherent_risk === 'Significant' ? 'badge-red' : r.inherent_risk === 'Higher' ? 'badge-amber' : 'badge-gray'}">${r.inherent_risk ?? '—'}</span></td><td>${r.control_risk ?? '—'}</td><td>${r.planned_response ?? '—'}</td><td>${r.status ?? '—'}</td></tr>`
    ).join('')
  ).join('')}
</table>
<p style="font-size:10pt;color:#666">Total risks identified: ${data.risks.length} across ${Object.keys(risksByArea).length} areas</p>
` : '<p class="section-note">No risks recorded.</p>'}

<!-- 5. SCOPING & AREAS -->
<h2>5. Scoping & areas</h2>
${data.areas.length > 0 ? `
<table>
  <tr><th>Area</th><th>Category</th><th>Status</th><th>Risk level</th></tr>
  ${data.areas.map((a: any) => `<tr><td>${areaName(a.area_code)}</td><td>${ENTITY_AREAS.has(a.area_code) ? 'Entity' : 'Account'}</td><td><span class="badge ${a.status === 'Signed off' ? 'badge-green' : a.status === 'Not started' ? 'badge-gray' : 'badge-blue'}">${a.status}</span></td><td><span class="badge ${a.risk_level === 'Higher' ? 'badge-red' : 'badge-gray'}">${a.risk_level ?? '—'}</span></td></tr>`).join('')}
</table>` : '<p class="section-note">Areas not yet scoped.</p>'}

<!-- 6. TRIAL BALANCE SUMMARY -->
<h2>6. Trial balance summary (ISA 520)</h2>
${data.tbLines.length > 0 ? (() => {
  const totalAssets = data.tbLines.filter((l: any) => l.balance > 0).reduce((s: number, l: any) => s + l.balance, 0)
  const totalLiab = data.tbLines.filter((l: any) => l.balance < 0).reduce((s: number, l: any) => s + Math.abs(l.balance), 0)
  const areaBalances: Record<string, number> = {}
  data.tbLines.forEach((l: any) => { if (l.area_code) areaBalances[l.area_code] = (areaBalances[l.area_code] ?? 0) + Math.abs(l.balance ?? 0) })
  const materialAreas = Object.entries(areaBalances).filter(([, v]) => v > pm).sort((a, b) => b[1] - a[1])
  return `
<div class="summary-cards">
  <div class="summary-card"><div class="value">${fmt(totalAssets)}</div><div class="label">Total assets</div></div>
  <div class="summary-card"><div class="value">${fmt(totalLiab)}</div><div class="label">Total liabilities</div></div>
  <div class="summary-card"><div class="value">${materialAreas.length}</div><div class="label">Material areas (above PM)</div></div>
</div>
${materialAreas.length > 0 ? `
<h3>Material balances by area</h3>
<table>
  <tr><th>Area</th><th style="text-align:right">Balance</th><th>vs PM</th></tr>
  ${materialAreas.map(([code, bal]) => `<tr><td>${areaName(code)}</td><td style="text-align:right">${fmt(bal)}</td><td><span class="badge badge-amber">${(bal / pm * 100).toFixed(0)}% of PM</span></td></tr>`).join('')}
</table>` : ''}
`})() : '<p class="section-note">No trial balance imported.</p>'}

<!-- 7. PROCEDURES PERFORMED -->
<h2 class="page-break">7. Audit procedures</h2>
${data.procedures.length > 0 ? (() => {
  const proceduresByArea: Record<string, any[]> = {}
  data.procedures.forEach((p: any) => {
    const key = p.area_code ?? 'General'
    ;(proceduresByArea[key] ??= []).push(p)
  })
  return `
<table>
  <tr><th>Area</th><th>Procedure</th><th>Type</th><th>ISA ref</th></tr>
  ${Object.entries(proceduresByArea).map(([area, procs]) =>
    procs.map((p: any, i: number) =>
      `<tr>${i === 0 ? `<td rowspan="${procs.length}" style="font-weight:600">${areaName(area)}</td>` : ''}<td>${p.title ?? '—'}</td><td>${p.ptype === 'D' ? 'Test of details' : p.ptype === 'A' ? 'Substantive analytical' : 'Other substantive'}</td><td>${p.isa_ref ?? '—'}</td></tr>`
    ).join('')
  ).join('')}
</table>
<p style="font-size:10pt;color:#666">Total: ${data.procedures.length} procedures (D: ${data.procedures.filter((p: any) => p.ptype === 'D').length}, A: ${data.procedures.filter((p: any) => p.ptype === 'A').length}, O: ${data.procedures.filter((p: any) => p.ptype === 'O').length})</p>`
})() : '<p class="section-note">No procedures recorded.</p>'}

<!-- 8. CONTROLS TESTING -->
<h2>8. Controls testing (ISA 330)</h2>
${data.controls.length > 0 ? `
<table>
  <tr><th>Control</th><th>Area</th><th>Type</th><th>Nature</th><th>Design effectiveness</th></tr>
  ${data.controls.map((c: any) => `<tr><td>${c.title ?? '—'}</td><td>${areaName(c.area_code ?? '')}</td><td>${c.control_type ?? '—'}</td><td>${c.nature ?? '—'}</td><td><span class="badge ${c.design_effectiveness === 'Effective' ? 'badge-green' : c.design_effectiveness === 'Ineffective' ? 'badge-red' : 'badge-gray'}">${c.design_effectiveness ?? '—'}</span></td></tr>`).join('')}
</table>
${data.controlTests.length > 0 ? `
<h3>Test results</h3>
<table>
  <tr><th>Control</th><th>Procedure</th><th>Sample size</th><th>Conclusion</th></tr>
  ${data.controlTests.map((ct: any) => {
    const ctrl = data.controls.find((c: any) => c.id === ct.control_id)
    return `<tr><td>${ctrl?.title ?? '—'}</td><td>${ct.test_procedure ?? '—'}</td><td>${ct.sample_size ?? '—'}</td><td><span class="badge ${ct.conclusion === 'Effective' ? 'badge-green' : ct.conclusion?.includes('Ineffective') ? 'badge-red' : 'badge-gray'}">${ct.conclusion ?? '—'}</span></td></tr>`
  }).join('')}
</table>` : ''}
` : '<p class="section-note">No controls documented.</p>'}

<!-- 9. SUBSTANTIVE TESTING -->
<h2>9. Substantive testing (ISA 330)</h2>
${data.substantiveTests.length > 0 ? `
<table>
  <tr><th>Area</th><th>Description</th><th>Type</th><th>Status</th><th>Conclusion</th></tr>
  ${data.substantiveTests.map((st: any) => `<tr><td>${areaName(st.area_code ?? '')}</td><td>${st.description ?? '—'}</td><td>${st.test_type ?? '—'}</td><td>${st.status ?? '—'}</td><td><span class="badge ${st.conclusion === 'Satisfactory' ? 'badge-green' : st.conclusion === 'Unsatisfactory' ? 'badge-red' : 'badge-gray'}">${st.conclusion ?? '—'}</span></td></tr>`).join('')}
</table>` : '<p class="section-note">No substantive tests recorded.</p>'}

<!-- 10. SAMPLING -->
<h2 class="page-break">10. Sampling (ISA 530)</h2>
${data.samples.length > 0 ? `
<table>
  <tr><th>Area</th><th>Method</th><th>Purpose</th><th>Population</th><th>Sample size</th><th>Status</th></tr>
  ${data.samples.map((s: any) => `<tr><td>${areaName(s.area_code ?? '')}</td><td>${s.method ?? '—'}</td><td>${s.purpose ?? '—'}</td><td>${s.population_size ?? '—'}</td><td>${s.sample_size ?? '—'}</td><td>${s.status ?? '—'}</td></tr>`).join('')}
</table>
${data.sampleItems.length > 0 ? `
<p style="font-size:10pt;color:#666">Items tested: ${data.sampleItems.length} — Exceptions: ${data.sampleItems.filter((i: any) => i.result?.includes('Exception')).length}</p>` : ''}
` : '<p class="section-note">No sampling performed.</p>'}

<!-- 11. MISSTATEMENTS (ISA 450) -->
<h2>11. Misstatements (ISA 450)</h2>
${data.misstatements.length > 0 ? `
<table>
  <tr><th>Area</th><th>Type</th><th>Description</th><th style="text-align:right">Dr</th><th style="text-align:right">Cr</th></tr>
  ${data.misstatements.map((m: any) => `<tr><td>${areaName(m.area_code ?? '')}</td><td><span class="badge ${m.misstatement_type === 'Factual' ? 'badge-red' : m.misstatement_type === 'Projected' ? 'badge-amber' : 'badge-blue'}">${m.misstatement_type}</span></td><td>${m.description ?? '—'}</td><td style="text-align:right">${m.amount_dr ? fmt(m.amount_dr) : '—'}</td><td style="text-align:right">${m.amount_cr ? fmt(m.amount_cr) : '—'}</td></tr>`).join('')}
</table>
<div class="summary-cards">
  <div class="summary-card"><div class="value">${fmt(totalMiss)}</div><div class="label">Total misstatements</div></div>
  <div class="summary-card"><div class="value">${overall > 0 ? (totalMiss / overall * 100).toFixed(1) + '%' : '—'}</div><div class="label">% of overall materiality</div></div>
  <div class="summary-card"><div class="value"><span class="badge ${totalMiss > overall ? 'badge-red' : totalMiss > pm ? 'badge-amber' : 'badge-green'}">${totalMiss > overall ? 'Material' : totalMiss > pm ? 'Above PM' : 'Below PM'}</span></div><div class="label">Assessment</div></div>
</div>
` : '<p class="section-note">No misstatements recorded.</p>'}

<!-- 12. COMPLETION -->
<h2 class="page-break">12. Completion (ISA 700)</h2>
${data.completionItems.length > 0 ? (() => {
  const grouped: Record<string, any[]> = {}
  data.completionItems.forEach((c: any) => {
    const cat = c.item?.category ?? 'Other'
    ;(grouped[cat] ??= []).push(c)
  })
  const answered = data.completionItems.filter((c: any) => c.response).length
  return `
<p style="font-size:10pt">Checklist progress: <strong>${answered} / ${data.completionItems.length}</strong></p>
${Object.entries(grouped).map(([cat, items]) => `
<h3>${cat}</h3>
<table>
  <tr><th>Item</th><th>Response</th><th>Comments</th></tr>
  ${items.map((c: any) => `<tr><td>${c.item?.question ?? '—'}${c.item?.blocks_signoff ? ' <span class="badge badge-red">BLOCKS</span>' : ''}</td><td><span class="badge ${c.response === 'Yes' ? 'badge-green' : c.response === 'No' ? 'badge-red' : 'badge-gray'}">${c.response ?? '—'}</span></td><td>${c.comments ?? ''}</td></tr>`).join('')}
</table>`).join('')}`
})() : '<p class="section-note">Completion checklist not started.</p>'}

${data.tcwg.length > 0 ? `
<h3>TCWG communications (ISA 260)</h3>
<table>
  <tr><th>Type</th><th>Subject</th><th>Method</th><th>To</th><th>Date</th><th>Response</th></tr>
  ${data.tcwg.map((t: any) => `<tr><td>${t.communication_type}</td><td>${t.subject}</td><td>${t.method}</td><td>${t.communicated_to ?? '—'}</td><td>${fmtDate(t.communicated_at)}</td><td>${t.response_received ? '<span class="badge badge-green">Received</span>' : '<span class="badge badge-gray">Pending</span>'}</td></tr>`).join('')}
</table>` : ''}

<!-- 13. CONCLUSIONS -->
<h2>13. Conclusions</h2>
${data.conclusions.length > 0 ? `
<table>
  <tr><th>Area</th><th>Result</th><th>Notes</th></tr>
  ${data.conclusions.map((c: any) => `<tr><td style="font-weight:600">${areaName(c.area_code)}</td><td><span class="badge ${c.result === 'Satisfactory' ? 'badge-green' : c.result === 'Unsatisfactory' ? 'badge-red' : 'badge-amber'}">${c.result ?? '—'}</span></td><td>${c.notes ?? ''}</td></tr>`).join('')}
</table>` : '<p class="section-note">Area conclusions not yet recorded.</p>'}

<div class="footer">
  <p>Generated by Lirva Audit Platform — ${new Date().toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' })} at ${new Date().toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}</p>
  <p>This document is confidential and intended for the engagement team and authorised reviewers only.</p>
</div>

</body></html>`

  // Open in new window for printing / save as PDF
  const win = window.open('', '_blank')
  if (win) {
    win.document.write(html)
    win.document.close()
    // Auto-trigger print dialog after a short delay
    setTimeout(() => win.print(), 500)
  }
}

// ---- Generate Excel ----

export function generateExcel(data: EngagementData) {
  const e = data.engagement
  const mat = data.materiality
  const overall = mat ? Math.round(mat.benchmark_amount * (mat.percentage / 100)) : 0
  const pm = mat ? Math.round(overall * (mat.pm_percentage / 100)) : 0
  const trivial = mat ? Math.round(overall * (mat.trivial_percentage / 100)) : 0
  const wb = XLSX.utils.book_new()

  // --- Sheet 1: Overview ---
  const overviewRows = [
    ['AUDIT PLANNING & SUMMARY MEMO'],
    [''],
    ['Client', e?.client_name ?? '—'],
    ['Year end', e?.year_end ?? '—'],
    ['Entity type', e?.entity_type ?? '—'],
    ['Audit type', e?.audit_type ?? '—'],
    ['Status', e?.status ?? '—'],
    ['Generated', new Date().toLocaleDateString('en-GB')],
    [''],
    ['ENGAGEMENT TEAM'],
    ['Name', 'Role', 'Side'],
    ...data.stakeholders.map((s: any) => [s.name, s.role, s.side]),
  ]
  const ws1 = XLSX.utils.aoa_to_sheet(overviewRows)
  ws1['!cols'] = [{ wch: 30 }, { wch: 30 }, { wch: 20 }]
  XLSX.utils.book_append_sheet(wb, ws1, '1. Overview')

  // --- Sheet 2: Materiality ---
  const matRows = [
    ['MATERIALITY (ISA 320)'],
    [''],
    ['Benchmark', mat?.benchmark ?? '—'],
    ['Benchmark amount', mat?.benchmark_amount ?? 0],
    ['Percentage', mat?.percentage ? `${mat.percentage}%` : '—'],
    ['Overall materiality', overall],
    ['PM percentage', mat?.pm_percentage ? `${mat.pm_percentage}%` : '—'],
    ['Performance materiality', pm],
    ['Trivial percentage', mat?.trivial_percentage ? `${mat.trivial_percentage}%` : '—'],
    ['Trivial threshold', trivial],
    ['Prior year overall', mat?.prior_year_overall ?? '—'],
    ['Specific materiality', mat?.specific_materiality ?? '—'],
    ['Specific items', mat?.specific_materiality_items ?? '—'],
    [''],
    ['Rationale', mat?.rationale ?? '—'],
  ]
  const ws2 = XLSX.utils.aoa_to_sheet(matRows)
  ws2['!cols'] = [{ wch: 25 }, { wch: 40 }]
  XLSX.utils.book_append_sheet(wb, ws2, '2. Materiality')

  // --- Sheet 3: Planning memo ---
  const memoSections = [
    'overall_strategy', 'key_risks_summary', 'industry_considerations',
    'regulatory_considerations', 'group_considerations', 'going_concern_indicators',
    'fraud_risk_factors', 'team_and_expertise', 'timing_considerations',
    'technology_tools', 'additional_matters',
  ]
  const memoLabels: Record<string, string> = {
    overall_strategy: 'Overall audit strategy',
    key_risks_summary: 'Key risks and significant matters',
    industry_considerations: 'Industry considerations',
    regulatory_considerations: 'Regulatory considerations',
    group_considerations: 'Group audit considerations',
    going_concern_indicators: 'Going concern indicators',
    fraud_risk_factors: 'Fraud risk factors',
    team_and_expertise: 'Team and expertise',
    timing_considerations: 'Timing',
    technology_tools: 'Technology and tools',
    additional_matters: 'Additional matters',
  }
  const memo = data.planningMemo
  const memoRows: any[][] = [
    ['PLANNING MEMO (ISA 300)'],
    ['Status', memo?.status ?? '—'],
    ['Approved', memo?.approved_at ? fmtDate(memo.approved_at) : '—'],
    [''],
    ...memoSections.flatMap(key => [
      [memoLabels[key]],
      [memo?.[key] ?? '—'],
      [''],
    ]),
  ]
  const ws3 = XLSX.utils.aoa_to_sheet(memoRows)
  ws3['!cols'] = [{ wch: 35 }, { wch: 60 }]
  XLSX.utils.book_append_sheet(wb, ws3, '3. Planning memo')

  // --- Sheet 4: Risk assessment ---
  const riskRows: any[][] = [
    ['RISK ASSESSMENT (ISA 315)'],
    [''],
    ['Area', 'Risk', 'Inherent risk', 'Control risk', 'Response', 'Status'],
    ...data.risks.map((r: any) => [
      areaName(r.area_code ?? ''), r.title ?? r.risk_id ?? '—',
      r.inherent_risk ?? '—', r.control_risk ?? '—',
      r.planned_response ?? '—', r.status ?? '—',
    ]),
  ]
  const ws4 = XLSX.utils.aoa_to_sheet(riskRows)
  ws4['!cols'] = [{ wch: 25 }, { wch: 40 }, { wch: 15 }, { wch: 15 }, { wch: 20 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws4, '4. Risks')

  // --- Sheet 5: Areas ---
  const areaRows: any[][] = [
    ['SCOPING & AREAS'],
    [''],
    ['Area code', 'Area', 'Category', 'Status', 'Risk level'],
    ...data.areas.map((a: any) => [
      a.area_code, areaName(a.area_code), ENTITY_AREAS.has(a.area_code) ? 'Entity' : 'Account',
      a.status ?? '—', a.risk_level ?? '—',
    ]),
  ]
  const ws5 = XLSX.utils.aoa_to_sheet(areaRows)
  ws5['!cols'] = [{ wch: 10 }, { wch: 30 }, { wch: 12 }, { wch: 20 }, { wch: 12 }]
  XLSX.utils.book_append_sheet(wb, ws5, '5. Areas')

  // --- Sheet 6: Trial balance ---
  const tbRows: any[][] = [
    ['TRIAL BALANCE (ISA 520)'],
    [''],
    ['Account code', 'Account name', 'Area', 'Balance', 'vs PM'],
    ...data.tbLines.map((l: any) => [
      l.account_code ?? '—', l.account_name ?? '—', areaName(l.area_code ?? ''),
      l.balance ?? 0, pm > 0 ? `${(Math.abs(l.balance ?? 0) / pm * 100).toFixed(1)}%` : '—',
    ]),
  ]
  const ws6 = XLSX.utils.aoa_to_sheet(tbRows)
  ws6['!cols'] = [{ wch: 15 }, { wch: 35 }, { wch: 25 }, { wch: 15 }, { wch: 12 }]
  XLSX.utils.book_append_sheet(wb, ws6, '6. Trial balance')

  // --- Sheet 7: Procedures ---
  const procRows: any[][] = [
    ['AUDIT PROCEDURES'],
    [''],
    ['Area', 'Procedure', 'Type', 'ISA ref'],
    ...data.procedures.map((p: any) => [
      areaName(p.area_code ?? ''), p.title ?? '—',
      p.ptype === 'D' ? 'Test of details' : p.ptype === 'A' ? 'Substantive analytical' : 'Other substantive',
      p.isa_ref ?? '—',
    ]),
  ]
  const ws7 = XLSX.utils.aoa_to_sheet(procRows)
  ws7['!cols'] = [{ wch: 25 }, { wch: 50 }, { wch: 25 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws7, '7. Procedures')

  // --- Sheet 8: Controls ---
  const ctrlRows: any[][] = [
    ['CONTROLS TESTING (ISA 330)'],
    [''],
    ['Control', 'Area', 'Type', 'Nature', 'Design effectiveness', 'Test procedure', 'Sample size', 'Conclusion'],
    ...data.controls.map((c: any) => {
      const test = data.controlTests.find((ct: any) => ct.control_id === c.id)
      return [
        c.title ?? '—', areaName(c.area_code ?? ''),
        c.control_type ?? '—', c.nature ?? '—', c.design_effectiveness ?? '—',
        test?.test_procedure ?? '—', test?.sample_size ?? '—', test?.conclusion ?? '—',
      ]
    }),
  ]
  const ws8 = XLSX.utils.aoa_to_sheet(ctrlRows)
  ws8['!cols'] = [{ wch: 30 }, { wch: 20 }, { wch: 12 }, { wch: 15 }, { wch: 20 }, { wch: 20 }, { wch: 12 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws8, '8. Controls')

  // --- Sheet 9: Substantive ---
  const subRows: any[][] = [
    ['SUBSTANTIVE TESTING (ISA 330)'],
    [''],
    ['Area', 'Description', 'Type', 'Status', 'Conclusion'],
    ...data.substantiveTests.map((st: any) => [
      areaName(st.area_code ?? ''), st.description ?? '—',
      st.test_type ?? '—', st.status ?? '—', st.conclusion ?? '—',
    ]),
  ]
  const ws9 = XLSX.utils.aoa_to_sheet(subRows)
  ws9['!cols'] = [{ wch: 25 }, { wch: 45 }, { wch: 25 }, { wch: 15 }, { wch: 20 }]
  XLSX.utils.book_append_sheet(wb, ws9, '9. Substantive')

  // --- Sheet 10: Sampling ---
  const sampRows: any[][] = [
    ['SAMPLING (ISA 530)'],
    [''],
    ['Area', 'Method', 'Purpose', 'Population', 'Sample size', 'Status'],
    ...data.samples.map((s: any) => [
      areaName(s.area_code ?? ''), s.method ?? '—', s.purpose ?? '—',
      s.population_size ?? '—', s.sample_size ?? '—', s.status ?? '—',
    ]),
  ]
  const ws10 = XLSX.utils.aoa_to_sheet(sampRows)
  ws10['!cols'] = [{ wch: 25 }, { wch: 15 }, { wch: 15 }, { wch: 12 }, { wch: 12 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws10, '10. Sampling')

  // --- Sheet 11: Misstatements ---
  const missRows: any[][] = [
    ['MISSTATEMENTS (ISA 450)'],
    [''],
    ['Area', 'Type', 'Description', 'Dr', 'Cr', 'Net'],
    ...data.misstatements.map((m: any) => [
      areaName(m.area_code ?? ''), m.misstatement_type ?? '—', m.description ?? '—',
      m.amount_dr ?? 0, m.amount_cr ?? 0, Math.abs((m.amount_dr ?? 0) - (m.amount_cr ?? 0)),
    ]),
    [''],
    ['Total net misstatements', '', '', '', '', data.misstatements.reduce((s: number, m: any) => s + Math.abs((m.amount_dr ?? 0) - (m.amount_cr ?? 0)), 0)],
    ['Overall materiality', '', '', '', '', overall],
    ['Assessment', '', '', '', '', data.misstatements.reduce((s: number, m: any) => s + Math.abs((m.amount_dr ?? 0) - (m.amount_cr ?? 0)), 0) > overall ? 'MATERIAL' : 'Not material'],
  ]
  const ws11 = XLSX.utils.aoa_to_sheet(missRows)
  ws11['!cols'] = [{ wch: 20 }, { wch: 15 }, { wch: 40 }, { wch: 15 }, { wch: 15 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws11, '11. Misstatements')

  // --- Sheet 12: Completion ---
  const compRows: any[][] = [
    ['COMPLETION (ISA 700)'],
    [''],
    ['Category', 'Item', 'Response', 'Comments', 'Blocks sign-off'],
    ...data.completionItems.map((c: any) => [
      c.item?.category ?? '—', c.item?.question ?? '—',
      c.response ?? '—', c.comments ?? '', c.item?.blocks_signoff ? 'Yes' : '',
    ]),
    [''],
    ['TCWG COMMUNICATIONS (ISA 260)'],
    [''],
    ['Type', 'Subject', 'Method', 'To', 'Date', 'Response received'],
    ...data.tcwg.map((t: any) => [
      t.communication_type, t.subject, t.method,
      t.communicated_to ?? '—', t.communicated_at ?? '—',
      t.response_received ? 'Yes' : 'No',
    ]),
  ]
  const ws12 = XLSX.utils.aoa_to_sheet(compRows)
  ws12['!cols'] = [{ wch: 25 }, { wch: 45 }, { wch: 15 }, { wch: 30 }, { wch: 15 }, { wch: 15 }]
  XLSX.utils.book_append_sheet(wb, ws12, '12. Completion')

  // --- Sheet 13: Conclusions ---
  const conclRows: any[][] = [
    ['CONCLUSIONS'],
    [''],
    ['Area', 'Result', 'Notes'],
    ...data.conclusions.map((c: any) => [
      areaName(c.area_code), c.result ?? '—', c.notes ?? '',
    ]),
  ]
  const ws13 = XLSX.utils.aoa_to_sheet(conclRows)
  ws13['!cols'] = [{ wch: 30 }, { wch: 20 }, { wch: 50 }]
  XLSX.utils.book_append_sheet(wb, ws13, '13. Conclusions')

  // Write and download
  const fileName = `Audit_Memo_${(e?.client_name ?? 'Engagement').replace(/[^a-zA-Z0-9]/g, '_')}_${new Date().toISOString().split('T')[0]}.xlsx`
  XLSX.writeFile(wb, fileName)
}
