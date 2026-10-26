import nodemailer from 'npm:nodemailer@10.2.1';
import { findiproSupportEmail, providerInvitationFrom, type ProviderInvitationMessage } from './provider_invitation_template.ts';

type Delivery = {status:'submitted'|'failed'|'unknown';messageId?:string};
type SmtpResult = {accepted?:unknown[];rejected?:unknown[];messageId?:unknown};
type SmtpMessage = ProviderInvitationMessage & {from:string;replyTo:string};
type SmtpClient = {sendMail:(message:SmtpMessage)=>Promise<SmtpResult>;close:()=>void};

export function gmailSmtpOptions(password:string) {
  return {
    host:'smtp.gmail.com',port:465,secure:true,
    auth:{user:findiproSupportEmail,pass:password.replace(/\s/g,'')},
    tls:{minVersion:'TLSv1.2' as const,servername:'smtp.gmail.com'},
    connectionTimeout:8000,greetingTimeout:5000,socketTimeout:10000,dnsTimeout:5000,
    pool:false,logger:false,debug:false,disableFileAccess:true,disableUrlAccess:true,
  };
}

export async function sendGmailInvitation(message:ProviderInvitationMessage,password:string,
  factory:(options:ReturnType<typeof gmailSmtpOptions>)=>SmtpClient=options=>nodemailer.createTransport(options),
):Promise<Delivery> {
  const options=gmailSmtpOptions(password);
  if(!/^[a-zA-Z0-9]{16}$/.test(options.auth.pass) || !/^[^\s@,<>]+@[^\s@,<>]+\.[^\s@,<>]+$/.test(message.to))
    return {status:'failed'};
  let client:SmtpClient|undefined;
  try {
    client=factory(options);
    const result=await client.sendMail({...message,from:providerInvitationFrom,replyTo:findiproSupportEmail});
    const addresses=(values:unknown[])=>values.map(value=>typeof value==='string'?value.toLowerCase():
      typeof value==='object' && value!==null && 'address' in value?String(value.address).toLowerCase():'');
    if(addresses(result.accepted??[]).includes(message.to.toLowerCase()))
      return {status:'submitted',messageId:typeof result.messageId==='string'?result.messageId:message.messageId};
    return {status:addresses(result.rejected??[]).includes(message.to.toLowerCase())?'failed':'unknown'};
  } catch(error) {
    const failure=error as {code?:string;command?:string;responseCode?:number};
    const rejected=typeof failure?.responseCode==='number' && failure.responseCode>=400;
    const beforeContent=['EAUTH','EDNS','ECONNECTION','ETLS','EENVELOPE','EMESSAGE'].includes(failure?.code??'') ||
      ['CONN','EHLO','HELO','STARTTLS','AUTH','AUTH PLAIN','AUTH LOGIN','MAIL FROM','RCPT TO'].includes(failure?.command??'');
    return {status:rejected || beforeContent?'failed':'unknown'};
  } finally { try {client?.close();}catch{/* Closing cannot undo SMTP acceptance. */} }
}
