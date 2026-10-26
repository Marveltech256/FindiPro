import { HttpError } from './backend.ts';

export function authorizeEvent(actorId: string, recipientId: string, event: Record<string, unknown>, type: string, admin = false): void {
  if (actorId === recipientId) throw new HttpError(400, 'Self notifications are not allowed');
  const owns = (key: string, id: string) => event[key] === id;
  let allowed = false;
  if (type === 'message') allowed = owns('sender_id', actorId) && owns('receiver_id', recipientId);
  if (type === 'hire_request') allowed = (owns('client_id', actorId) || owns('customer_id', actorId)) && owns('provider_id', recipientId);
  if (['hire_accepted', 'hire_rejected', 'job_started', 'job_completed'].includes(type)) {
    const statuses: Record<string, string[]> = { hire_accepted: ['accepted'], hire_rejected: ['declined','rejected','cancelled'], job_started: ['in_progress'], job_completed: ['completed'] };
    allowed = owns('provider_id', actorId) && (owns('client_id', recipientId) || owns('customer_id', recipientId)) && statuses[type].includes(String(event.status));
  }
  if (['hire_cancelled','job_cancelled'].includes(type)) allowed = event.status === 'cancelled' &&
    (owns('client_id', actorId) || owns('customer_id', actorId)) && owns('provider_id', recipientId);
  if (type === 'quotation_request') allowed = owns('client_id', actorId) && owns('provider_id', recipientId) && event.status === 'requested';
  if (type === 'quotation_received') allowed = owns('provider_id', actorId) && owns('client_id', recipientId) && event.status === 'sent';
  if (['quotation_accepted','quotation_rejected'].includes(type)) allowed = owns('client_id', actorId) && owns('provider_id', recipientId) && event.status === (type === 'quotation_accepted' ? 'accepted' : 'rejected');
  if (type === 'review') allowed = owns('customer_id', actorId) && owns('provider_id', recipientId);
  if (type === 'verification') allowed = admin && owns('provider_id', recipientId);
  // Payment notifications deliberately remain disabled until real billing is approved.
  if (!allowed) throw new HttpError(403, 'Notification does not match an authorized event');
}
