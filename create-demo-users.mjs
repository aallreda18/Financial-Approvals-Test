// Create database-backed test accounts through Supabase Auth Admin.
// Run locally only; never commit the service-role key or demo passwords.
const supabaseUrl=process.env.SUPABASE_URL;
const serviceKey=process.env.SUPABASE_SERVICE_ROLE_KEY;
if(!supabaseUrl||!serviceKey)throw new Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in your local shell.');
const demo=[
  {label:'student',email:process.env.DEMO_STUDENT_EMAIL,password:process.env.DEMO_STUDENT_PASSWORD,name:'Demo Student',team:process.env.DEMO_STUDENT_TEAM||'Communications',role:'student'},
  {label:'supervisor',email:process.env.DEMO_SUPERVISOR_EMAIL,password:process.env.DEMO_SUPERVISOR_PASSWORD,name:'Demo Supervisor',team:process.env.DEMO_SUPERVISOR_TEAM||'Communications',role:'supervisor'},
  {label:'admin',email:process.env.DEMO_ADMIN_EMAIL,password:process.env.DEMO_ADMIN_PASSWORD,name:'Demo Admin',team:'Administration',role:'admin'},
];
const headers={'apikey':serviceKey,'Authorization':`Bearer ${serviceKey}`,'Content-Type':'application/json'};
async function api(path,init={}){const res=await fetch(`${supabaseUrl}${path}`,{...init,headers:{...headers,...init.headers}});let data;try{data=await res.json()}catch{data={}}if(!res.ok)throw new Error(`${path}: ${data.msg||data.message||data.error_description||res.statusText}`);return data}
for(const d of demo){
  if(!d.email||!d.password)throw new Error(`Set DEMO_${d.label.toUpperCase()}_EMAIL and DEMO_${d.label.toUpperCase()}_PASSWORD first.`);
  if(!d.email.toLowerCase().endsWith('@byu.edu'))throw new Error(`${d.email} must use @byu.edu.`);
  if(d.password.length<8)throw new Error(`${d.label} password must have at least 8 characters.`);
  let user;
  const found=await api('/auth/v1/admin/users?page=1&per_page=1000');
  user=found.users?.find(u=>u.email?.toLowerCase()===d.email.toLowerCase());
  if(!user)user=await api('/auth/v1/admin/users',{method:'POST',body:JSON.stringify({email:d.email,password:d.password,email_confirm:true,user_metadata:{name:d.name,team:d.team}})});
  const uid=user.id||user.user?.id;
  await api(`/rest/v1/profiles?id=eq.${uid}`,{method:'PATCH',headers:{Prefer:'return=minimal'},body:JSON.stringify({name:d.name,team:d.team,role:d.role,active:true})});
  console.log(`Ready: ${d.label} test account ${d.email} (${d.team}, ${d.role})`);
}
console.log('Accounts are stored in Supabase Auth and profiles. Keep passwords in your private password manager.');
