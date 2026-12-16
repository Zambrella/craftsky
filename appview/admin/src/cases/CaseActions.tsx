import { useEffect, useState, type FormEvent } from 'react'
import { request } from '../api'
import { base, effectLabels, label, reasons, type CaseDetail, type Effect, type Review } from './model'
import { FollowUp } from './FollowUp'
import { EffectChoices } from './EffectChoices'
import { CommandPanel } from '../workspaces/CommandPanel'
import { PreserveForm, type EvidenceCapabilities } from '../workspaces/PreserveForm'

export function CaseActions({detail, canPreserve, ...props}: {detail:CaseDetail;canPreserve:boolean;disabled:boolean;refresh:()=>Promise<void>;onSessionExpired:()=>void;onLocked:(v:boolean)=>void}) {
  const [capabilities, setCapabilities] = useState<EvidenceCapabilities | null>(null)
  const preserveFromCase = canPreserve && detail.origin !== 'systemDetected' && !!detail.subjectUri && !!detail.subjectCidSnapshot
  useEffect(() => {
    if (!preserveFromCase) return
    const controller = new AbortController()
    void request<EvidenceCapabilities>('/v1/admin/safety/evidence/capabilities', {signal: controller.signal})
      .then(setCapabilities).catch(() => {})
    return () => controller.abort()
  }, [preserveFromCase])
  const feedback = detail.subjectType === 'feedback'
  if (feedback && detail.state === 'resolved') return null
  return <CommandPanel {...props} basePath={`${base}/${detail.caseReference}`} reference={detail.caseReference} revision={detail.revision} title={detail.state==='open'?'Record a decision':'Review and follow up'}>{(review,epoch) => <>
    {preserveFromCase && <PreserveForm key={`evidence-${epoch}`} capabilities={capabilities} onReading={props.onLocked}
      review={command => review({...command, expectedRevision: null})}/>}
    {canPreserve && detail.incidentReference && <p><a href={`#/incidents/${encodeURIComponent(detail.incidentReference)}`}>Open linked safety incident</a></p>}
    {detail.state==='open' ? <DecisionForm feedback={feedback} key={epoch} review={review}/> : <FollowUp key={`${detail.revision}:${epoch}`} detail={detail} review={review}/>}
  </>}</CommandPanel>
}

function DecisionForm({ review, feedback }: { feedback: boolean; review: (r: Review) => void }) {
  const [disposition, setDisposition] = useState('noAction')
  const [reason, setReason] = useState('spam')
  const [evidenceNotes, setEvidence] = useState('')
  const [userSafeDetail, setExplanation] = useState('')
  const [severityRationale, setSeverity] = useState('')
  const [illegalContentRationale, setIllegalRationale] = useState('')
  const [legalClassification, setLegal] = useState('unassessed')
  const [consequences, setEffects] = useState<Effect[]>([])
  const violation = disposition === 'violation'
  const illegal = reason === 'illegal_content'
  function submit(event: FormEvent) {
    event.preventDefault()
    const body = violation ? { disposition, reason, evidenceNotes: evidenceNotes.trim(), userSafeDetail: userSafeDetail.trim(), legalClassification, ...(illegal ? { illegalContentRationale: illegalContentRationale.trim() } : {}), consequences, ...(consequences.includes('severeSuspension') ? { severityRationale: severityRationale.trim() } : {}) } : { disposition, ...(evidenceNotes.trim() ? { evidenceNotes: evidenceNotes.trim() } : {}) }
    review({ title: 'Decision', endpoint: 'decisions', body, summary: [violation ? `Violation: ${label(reason)}` : 'No action. Resolve without consequences.', ...consequences.filter(() => violation).map(e => effectLabels[e]), `Internal notes: ${evidenceNotes || 'None'}`, ...(violation ? [`Explanation for owner: ${userSafeDetail || 'No additional explanation'}`, `Legal classification: ${label(legalClassification)}`, ...(illegal ? [`Internal illegal-content rationale: ${illegalContentRationale.trim()}`] : []), ...(consequences.includes('severeSuspension') ? [`Severe suspension rationale: ${severityRationale}`] : [])] : [])] })
  }
  return <form onSubmit={submit} className="case-form"><label>Decision<select value={disposition} onChange={e => setDisposition(e.target.value)}><option value="noAction">No action</option>{!feedback && <option value="violation">Policy violation</option>}</select></label>
    {violation && <label>Policy reason<select value={reason} onChange={e => setReason(e.target.value)}>{reasons.map(r => <option value={r} key={r}>{label(r)}</option>)}</select></label>}
    <label>Internal evidence notes<textarea value={evidenceNotes} required={violation} maxLength={10000} onChange={e => setEvidence(e.target.value)}/></label><p className="hint">For operators only. Keep evidence factual and relevant.</p>
    {violation && <><label>Explanation for the account owner<textarea value={userSafeDetail} required={illegal} maxLength={10000} onChange={e => setExplanation(e.target.value)}/></label><p className="hint">Visible to the account owner. Do not include reporter identities, private evidence or internal notes.</p>
      {illegal && <><label>Illegal-content rationale<textarea required maxLength={10000} value={illegalContentRationale} onChange={e => setIllegalRationale(e.target.value)}/></label><p className="hint">For operators only. Identify the offence or legal basis, supporting facts and reasoning. A report is an allegation, not a legal finding. Use a specific policy reason when it fits.</p></>}
      <EffectChoices legend="Consequences" choices={Object.keys(effectLabels) as Effect[]} value={consequences} onChange={setEffects}/>
      {consequences.includes('severeSuspension') && <label>Severe suspension rationale<textarea required value={severityRationale} maxLength={10000} onChange={e => setSeverity(e.target.value)}/></label>}
      <label>Legal classification<select value={legalClassification} onChange={e => setLegal(e.target.value)}>{['unassessed', 'childSexualExploitation', 'intimateImageAbuse', 'credibleThreat', 'otherIllegalContent'].map(v => <option value={v} key={v}>{label(v)}</option>)}</select></label>
      <p className="hint">Choose at most one content visibility consequence. Strikes and severe suspensions require a qualifying policy reason. Other illegal content also requires an assessed Other illegal content classification, internal legal rationale and safe owner explanation. Severe fraud or self-harm decisions must concern supported serious wrongdoing, not an ordinary dispute or help-seeking. The server validates each decision.</p>
    </>}
    <button className="primary" disabled={violation && (!evidenceNotes.trim() || !consequences.length || (illegal && (!illegalContentRationale.trim() || !userSafeDetail.trim() || legalClassification !== 'otherIllegalContent')))}>Review decision</button>
  </form>
}
