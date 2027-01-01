import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors={
  'Access-Control-Allow-Origin':'*',
  'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
};
const json=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{...cors,'Content-Type':'application/json'}});

Deno.serve(async (req)=>{
  if(req.method==='OPTIONS')return new Response('ok',{headers:cors});
  if(req.method!=='POST')return json({sent:false,error:'POST required'},405);
  const supabaseUrl=Deno.env.get('SUPABASE_URL')||'';
  const anonKey=Deno.env.get('SUPABASE_ANON_KEY')||'';
  const serviceKey=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
  const resendKey=Deno.env.get('RESEND_API_KEY')||'';
  const from=Deno.env.get('EMAIL_FROM')||'';
  if(!supabaseUrl||!anonKey||!serviceKey||!resendKey||!from)return json({sent:false,error:'Email is not configured. Set RESEND_API_KEY and EMAIL_FROM as Edge Function secrets.'});
  const auth=req.headers.get('Authorization');
  if(!auth)return json({sent:false,error:'Sign-in required.'},401);
  const caller=createClient(supabaseUrl,anonKey,{global:{headers:{Authorization:auth}}});
  const {data:{user},error:authError}=await caller.auth.getUser();
  if(authError||!user)return json({sent:false,error:'Sign-in required.'},401);
  let body:{request_id?:string};
  try{body=await req.json()}catch{return json({sent:false,error:'Invalid request body.'},400)}
  if(!body.request_id)return json({sent:false,error:'request_id is required.'},400);
  const admin=createClient(supabaseUrl,serviceKey,{auth:{persistSession:false}});
  const {data:request,error}=await admin.from('financial_requests').select('id,requester_id,requester_name,team,vendor,description,estimated_cost,event_name,event_date,created_at').eq('id',body.request_id).single();
  if(error||!request)return json({sent:false,error:'Request not found.'},404);
  if(request.requester_id!==user.id)return json({sent:false,error:'Not allowed.'},403);
  const {data:supervisors}=await admin.from('profiles').select('id').eq('team',request.team).eq('active',true).in('role',['supervisor','admin']).neq('id',user.id);
  if(!supervisors?.length)return json({sent:false,error:'No active supervisor is assigned to this team yet.'});
  const ids=supervisors.map(p=>p.id);
  const {data:users,error:userError}=await admin.auth.admin.listUsers({page:1,perPage:1000});
  if(userError)return json({sent:false,error:'Could not resolve supervisor email addresses.'},502);
  const recipients=users.users.filter(u=>ids.includes(u.id)&&u.email).map(u=>u.email!);
  if(!recipients.length)return json({sent:false,error:'The assigned supervisor has no email address.'});
  const message={from,to:recipients,subject:`Financial approval needed: ${request.vendor}`,html:`<p>A financial approval request needs review.</p><ul><li><b>Requester:</b> ${escapeHtml(request.requester_name)}</li><li><b>Team:</b> ${escapeHtml(request.team)}</li><li><b>Vendor:</b> ${escapeHtml(request.vendor)}</li><li><b>Event:</b> ${escapeHtml(request.event_name)}</li><li><b>Estimated cost:</b> $${Number(request.estimated_cost).toFixed(2)}</li></ul><p>Sign in to Financial Approvals to review it.</p>`};
  const result=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:`Bearer ${resendKey}`,'Content-Type':'application/json'},body:JSON.stringify(message)});
  if(!result.ok){const detail=await result.text();console.error('Resend error',result.status,detail);return json({sent:false,error:'Email provider rejected the message. Check Resend setup and sender verification.'},502)}
  return json({sent:true});
});

function escapeHtml(value:string){return value.replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))}
