export const findiproAppUrl = 'https://play.google.com/store/apps/details?id=com.findipro.com';
export const findiproWebUrl = 'https://findipro-7fe13.web.app/';
export const findiproSupportEmail = 'findiprosupport@gmail.com';
export const providerInvitationSubject = 'Welcome to FindiPro — your free business account is ready';
export const providerInvitationFrom = `The FindiPro Team <${findiproSupportEmail}>`;

export type ProviderInvitationMessage = {
  to: string;
  subject: string;
  text: string;
  html: string;
  messageId: string;
};

const escapeHtml = (value:string):string => value.replace(/[&<>"']/g,char=>({
  '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;',
}[char]!));

export function invitationText(name:string,email:string,setupLink:string):string {
  return `Hello ${name.trim() || 'there'},\n\n`+
    'Greetings from the FindiPro team!\n\n'+
    'We recently came across your business and were impressed by what you offer. We believe your business deserves greater visibility and more opportunities to connect with customers looking for genuine, reliable service providers in their area.\n\n'+
    'That is why we would love to welcome you to FindiPro, a platform designed to connect customers with trusted local businesses and service providers.\n\n'+
    'Good news! We have already created an account for your business, and listing your business on FindiPro is completely free.\n\n'+
    'GET STARTED WITH YOUR FINDIPRO ACCOUNT\n\n'+
    'To access your account and complete your registration, follow these steps:\n\n'+
    '1. Set up your password\n'+
    'Use the secure link below to set your password and gain access to your FindiPro account.\n'+
    `${setupLink}\n\nSign in with: ${email}\n\n`+
    '2. Download the FindiPro app\n'+
    'Download FindiPro from the Google Play Store using the link below:\n'+
    `Download FindiPro: ${findiproAppUrl}\n\n`+
    '3. Complete your business profile\n'+
    'Log in to the application, review your account details, and complete your business profile by adding your services and other relevant information. This will help potential customers discover your business on the platform.\n\n'+
    `You can also use FindiPro online: ${findiproWebUrl}\n\n`+
    'NEED ASSISTANCE?\n\n'+
    'If you have any questions or need help accessing your account or completing your setup, please contact our support team at '+
    `${findiproSupportEmail}. We will be happy to assist you.\n\n`+
    'We are excited to welcome your business to FindiPro and look forward to helping you connect with more potential customers.\n\n'+
    'Thank you for being part of our growing community!\n\n'+
    'Kind regards,\nThe FindiPro Team\nConnecting People with Trusted Local Services';
}

export function invitationHtml(name:string,email:string,setupLink:string):string {
  const url=new URL(setupLink);
  if(url.protocol!=='https:')throw new Error('A secure setup link is required');
  const safeName=escapeHtml(name.trim() || 'there'),safeEmail=escapeHtml(email),safeLink=escapeHtml(setupLink);
  const button='display:inline-block;padding:14px 24px;background:#558b2f;color:#ffffff;text-decoration:none;border-radius:8px;font-weight:700;';
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Welcome to FindiPro</title></head>
<body style="margin:0;padding:0;background:#f3f6ef;color:#243024;font-family:Arial,Helvetica,sans-serif;line-height:1.65;">
<div style="display:none;max-height:0;overflow:hidden;">Your free FindiPro business account is ready. Set your password and complete your profile.</div>
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f3f6ef;"><tr><td align="center" style="padding:28px 12px;">
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:640px;background:#ffffff;border:1px solid #dde5d7;border-radius:12px;">
<tr><td style="padding:26px 28px;background:#315b24;color:#ffffff;border-radius:12px 12px 0 0;">
<div style="font-size:28px;font-weight:700;">FindiPro</div><div style="font-size:14px;">Connecting People with Trusted Local Services</div></td></tr>
<tr><td style="padding:28px;font-size:16px;">
<p style="margin-top:0;">Hello ${safeName},</p>
<p><strong>Greetings from the FindiPro team!</strong></p>
<p>We recently came across your business and were impressed by what you offer. We believe your business deserves greater visibility and more opportunities to connect with customers looking for genuine, reliable service providers in their area.</p>
<p>That is why we would love to welcome you to <strong>FindiPro</strong>, a platform designed to connect customers with trusted local businesses and service providers.</p>
<p style="padding:16px;background:#edf5e6;border-left:4px solid #558b2f;"><strong>Good news! We have already created an account for your business, and listing your business on FindiPro is completely free.</strong></p>
<h1 style="font-size:22px;line-height:1.35;color:#315b24;margin-top:28px;">Get Started with Your FindiPro Account</h1>
<p>To access your account and complete your registration, follow these steps:</p>
<h2 style="font-size:18px;margin-top:24px;">1. Set up your password</h2>
<p>Use the secure link below to set your password and gain access to your FindiPro account.</p>
<p style="margin:22px 0;"><a href="${safeLink}" style="${button}">Set up your password</a></p>
<p style="font-size:14px;overflow-wrap:anywhere;word-break:break-word;">If the button does not open, copy this link into your browser:<br><a href="${safeLink}" style="color:#315b24;">${safeLink}</a></p>
<p><strong>Sign in with:</strong> ${safeEmail}</p>
<h2 style="font-size:18px;margin-top:26px;">2. Download the FindiPro app</h2>
<p>Download FindiPro from the Google Play Store using the link below:</p>
<p><a href="${findiproAppUrl}" style="${button}">Download FindiPro</a></p>
<p style="font-size:14px;overflow-wrap:anywhere;word-break:break-word;"><a href="${findiproAppUrl}" style="color:#315b24;">${findiproAppUrl}</a></p>
<h2 style="font-size:18px;margin-top:26px;">3. Complete your business profile</h2>
<p>Log in to the application, review your account details, and complete your business profile by adding your services and other relevant information. This will help potential customers discover your business on the platform.</p>
<p>You can also <a href="${findiproWebUrl}" style="color:#315b24;">use FindiPro online</a>.</p>
<h2 style="font-size:20px;color:#315b24;margin-top:28px;">Need Assistance?</h2>
<p>If you have any questions or need help accessing your account or completing your setup, please contact our support team at <a href="mailto:${findiproSupportEmail}" style="color:#315b24;font-weight:700;">${findiproSupportEmail}</a>. We will be happy to assist you.</p>
<p>We are excited to welcome your business to FindiPro and look forward to helping you connect with more potential customers.</p>
<p>Thank you for being part of our growing community!</p>
<p style="margin-bottom:0;">Kind regards,<br><strong>The FindiPro Team</strong><br><em>Connecting People with Trusted Local Services</em></p>
</td></tr><tr><td style="padding:18px 28px;border-top:1px solid #e2e8dc;font-size:13px;color:#566452;">FindiPro &middot; <a href="mailto:${findiproSupportEmail}" style="color:#315b24;">${findiproSupportEmail}</a></td></tr>
</table></td></tr></table></body></html>`;
}
