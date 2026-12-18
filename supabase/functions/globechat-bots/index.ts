import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";

const url = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-globechat-bot-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json"
};
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: cors });
const randomToken = () => "gcb_" + Array.from(crypto.getRandomValues(new Uint8Array(32)), b => b.toString(16).padStart(2,"0")).join("");
const sha256 = async (value: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))), b => b.toString(16).padStart(2,"0")).join("");
const slug = (s: string) => s.toLowerCase().replace(/[^a-z0-9_-]/g,"").slice(0,32);

async function signedInUser(req: Request) {
  const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const client = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await client.auth.getUser(token);
  return error ? null : data.user;
}
async function botFromRequest(req: Request) {
  const token = req.headers.get("x-globechat-bot-token") || (req.headers.get("authorization") || "").replace(/^Bot\s+/i, "");
  if (!token.startsWith("gcb_")) return null;
  const hash = await sha256(token);
  const { data } = await admin.from("gc_bots").select("*").eq("token_hash", hash).eq("enabled", true).maybeSingle();
  if (data) await admin.from("gc_bots").update({ last_used_at: new Date().toISOString() }).eq("id", data.id);
  return data;
}
async function isServerManager(serverId: string, userId: string) {
  const { data: server } = await admin.from("gc_servers").select("owner_id").eq("id",serverId).maybeSingle();
  if (server?.owner_id === userId) return true;
  const { data: member } = await admin.from("gc_server_members").select("role,role_id").eq("server_id",serverId).eq("user_id",userId).maybeSingle();
  if (!member) return false;
  if (["owner","admin"].includes(member.role)) return true;
  if (member.role_id) {
    const { data: role } = await admin.from("gc_server_roles").select("permissions").eq("id",member.role_id).maybeSingle();
    return role?.permissions?.manage_server === true || role?.permissions?.manage_channels === true;
  }
  return false;
}


const OFFICIAL_ADMIN_ID="f6a4d70d-67c1-47eb-86ce-4afa671dbbfd";
const SYSTEM_COMMANDS=[
{name:"help",description:"Show official GlobeChat commands.",options:[]},
{name:"ping",description:"Check bot status.",options:[]},
{name:"say",description:"Speak as GlobeChat (moderators).",options:[{name:"message",description:"Message",type:3,required:true}]},
{name:"clear",description:"Delete recent messages (moderators).",options:[{name:"amount",description:"1 to 100",type:4,required:true}]},
{name:"serverinfo",description:"Show server information.",options:[]},
{name:"8ball",description:"Ask the magic 8-ball.",options:[{name:"question",description:"Question",type:3,required:true}]},
{name:"announce",description:"Post an announcement (moderators).",options:[{name:"message",description:"Announcement",type:3,required:true}]},
{name:"welcome",description:"Set the welcome message.",options:[{name:"message",description:"Use {user} and {server}",type:3,required:true}]}
];
async function officialBotId(){const {data}=await admin.from("gc_system_bot_identity").select("bot_user_id").eq("singleton",true).maybeSingle();return data?.bot_user_id||null;}
async function ensureOfficialBot(user:any){
 if(user?.id!==OFFICIAL_ADMIN_ID)return {error:"Only the platform owner can initialize the official bot."};
 const old=await officialBotId();if(old){const {data:existingServers,error:lookupError}=await admin.from("gc_servers").select("id");if(lookupError)return {error:lookupError.message,bot_user_id:old};if(existingServers?.length){const {error:syncError}=await admin.from("gc_server_members").upsert(existingServers.map(s=>({server_id:s.id,user_id:old,role:"member"})),{onConflict:"server_id,user_id"});if(syncError)return {error:syncError.message,bot_user_id:old};}return {bot_user_id:old,joined_servers:existingServers?.length||0};}
 const {data,error}=await admin.auth.admin.createUser({email:"official-globechat-bot@bots.globechat.invalid",password:randomToken()+"A1!",email_confirm:true,user_metadata:{globechat_bot:true,official_globechat_bot:true,username:"globechat",display_name:"GlobeChat"}});
 if(error||!data.user)return {error:error?.message||"Could not create bot account."};
 const uid=data.user.id;
 const {error:profileUpdateError}=await admin.from("gc_profiles").update({display_name:"GlobeChat",about:"The official GlobeChat server assistant.",status:"online",is_bot:true}).eq("id",uid);
 if(profileUpdateError){await admin.auth.admin.deleteUser(uid);return {error:profileUpdateError.message};}
 const ins=await admin.from("gc_system_bot_identity").insert({singleton:true,bot_user_id:uid});
 if(ins.error){await admin.auth.admin.deleteUser(uid);return {error:ins.error.message};}
 return {bot_user_id:uid,created:true};
}
async function canModerate(sid:string,uid:string){const {data:s}=await admin.from("gc_servers").select("owner_id").eq("id",sid).maybeSingle();if(s?.owner_id===uid)return true;const {data:m}=await admin.from("gc_server_members").select("role,role_id").eq("server_id",sid).eq("user_id",uid).maybeSingle();if(!m)return false;if(["owner","admin","moderator"].includes(m.role))return true;if(m.role_id){const {data:r}=await admin.from("gc_server_roles").select("permissions").eq("id",m.role_id).maybeSingle();return r?.permissions?.manage_messages===true||r?.permissions?.manage_server===true;}return false;}
async function runOfficial(name:string,o:any,sid:string,cid:string,user:any){
 const bid=await officialBotId();if(!bid)return {error:"Official bot not initialized. The platform owner must sign in once."};
 const {data:s}=await admin.from("gc_servers").select("id,name").eq("id",sid).maybeSingle();const {data:c}=await admin.from("gc_channels").select("id").eq("id",cid).eq("server_id",sid).maybeSingle();if(!s||!c)return {error:"Channel not found."};
 const mod=await canModerate(sid,user.id);let content="";
 if(name==="help")content="**GlobeChat official bot**\n/help · /ping · /say · /clear · /serverinfo · /8ball · /announce · /welcome";
 else if(name==="ping")content="Pong! GlobeChat bot is online.";
 else if(name==="say"){if(!mod)return {error:"Moderator permissions required."};content=String(o.message||"").trim();}
 else if(name==="announce"){if(!mod)return {error:"Moderator permissions required."};content="📢 **"+s.name+" — Announcement**\n"+String(o.message||"").trim();}
 else if(name==="serverinfo"){const {count}=await admin.from("gc_server_members").select("*",{count:"exact",head:true}).eq("server_id",sid);content="**"+s.name+"**\nMembers: "+(count??"unknown");}
 else if(name==="8ball"){const a=["It is certain.","Without a doubt.","Signs point to yes.","Ask again later.","Cannot predict that now.","Don't count on it.","Very doubtful."];content="🎱 "+a[Math.floor(Math.random()*a.length)];}
 else if(name==="welcome"){if(!mod)return {error:"Server manager permissions required."};const message=String(o.message||"").trim().slice(0,1000);if(!message)return {error:"Enter a welcome message."};const {error}=await admin.from("gc_server_bot_settings").upsert({server_id:sid,welcome_enabled:true,welcome_message:message,updated_at:new Date().toISOString()},{onConflict:"server_id"});if(error)return {error:error.message};content="Welcome message saved. Use {user} and {server} placeholders.";}
 else if(name==="clear"){if(!mod)return {error:"Moderator permissions required."};const n=Number(o.amount);if(!Number.isInteger(n)||n<1||n>100)return {error:"Choose 1 to 100."};const {data:rows,error}=await admin.from("gc_messages").select("id").eq("channel_id",cid).order("created_at",{ascending:false}).limit(n);if(error)return {error:error.message};const ids=(rows||[]).map(x=>x.id);if(ids.length){const {error:e}=await admin.from("gc_messages").delete().in("id",ids).eq("channel_id",cid);if(e)return {error:e.message};}content="🧹 Deleted "+ids.length+" recent messages.";}
 if(!content.trim())return {error:"Unknown command or empty message."};
 const {error}=await admin.from("gc_messages").insert({channel_id:cid,user_id:bid,content:content.slice(0,4000)});return error?{error:error.message}:{executed:true};
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Use POST." },405);
  try {
    const body = await req.json();
    const action = String(body.action || "");

    if(action==="ensure_official_bot"){const user=await signedInUser(req);if(!user)return reply({error:"Sign in first."},401);const r=await ensureOfficialBot(user);return r.error?reply({error:r.error},403):reply({official_bot:r});}

    if (action === "list_available_commands" || action === "invoke_command") {
      const user = await signedInUser(req);
      if (!user) return reply({error:"Sign in to use server commands."},401);
      const serverId=String(body.server_id||"");
      if(!serverId) return reply({error:"A server is required."},400);
      const {data:member}=await admin.from("gc_server_members").select("user_id").eq("server_id",serverId).eq("user_id",user.id).maybeSingle();
      if(!member) return reply({error:"You are not a member of this server."},403);
      if(action==="list_available_commands"){
        const botIdentity=await officialBotId();
        const {data:installs,error:installError}=await admin.from("gc_bot_installations").select("bot_id").eq("server_id",serverId);
        if(installError) return reply({error:installError.message},400);
        const botIds=(installs||[]).map(x=>x.bot_id);
        if(!botIds.length) return reply({commands:botIdentity?SYSTEM_COMMANDS.map(c=>({...c,id:"official-"+c.name,bot_id:"official",bot_name:"GlobeChat"})):[]});
        const {data:commands,error}=await admin.from("gc_bot_commands").select("id,bot_id,name,description,options,server_id").in("bot_id",botIds).or("server_id.is.null,server_id.eq."+serverId).order("name");
        if(error) return reply({error:error.message},400);
        const {data:bots}=await admin.from("gc_bots").select("id,name,username").in("id",botIds);
        const names=new Map((bots||[]).map(b=>[b.id,b.name]));
        return reply({commands:[...(botIdentity?SYSTEM_COMMANDS.map(c=>({...c,id:"official-"+c.name,bot_id:"official",bot_name:"GlobeChat"})):[]),...(commands||[]).map(c=>({...c,bot_name:names.get(c.bot_id)||"Bot"}))]});
      }
      if(action==="invoke_command"){
        const name=slug(String(body.name||""));
        if(SYSTEM_COMMANDS.some(c=>c.name===name)){const result=await runOfficial(name,body.options||{},serverId,String(body.channel_id||""),user);return result.error?reply({error:result.error},403):reply({accepted:true,bot_name:"GlobeChat",...result});}
        const channelId=String(body.channel_id||"");
        const options=body.options&&typeof body.options==="object"?body.options:{};
        const {data:channel}=await admin.from("gc_channels").select("id,server_id").eq("id",channelId).eq("server_id",serverId).maybeSingle();
        if(!channel) return reply({error:"Channel not found in this server."},404);
        const {data:installs,error:installError}=await admin.from("gc_bot_installations").select("bot_id,permissions").eq("server_id",serverId);
        if(installError) return reply({error:installError.message},400);
        const botIds=(installs||[]).filter(i=>i.permissions?.view_channels!==false).map(i=>i.bot_id);
        if(!botIds.length) return reply({error:"No bot with that command is installed here."},404);
        const {data:command}=await admin.from("gc_bot_commands").select("id,bot_id,name,description,options,server_id").in("bot_id",botIds).eq("name",name).or("server_id.is.null,server_id.eq."+serverId).limit(1).maybeSingle();
        if(!command) return reply({error:"That command is not available in this server."},404);
        const {data:bot}=await admin.from("gc_bots").select("id,bot_user_id,name,username").eq("id",command.bot_id).eq("enabled",true).maybeSingle();
        if(!bot) return reply({error:"The bot is currently unavailable."},404);
        const interactionId=crypto.randomUUID();
        const {data:profile}=await admin.from("gc_profiles").select("id,username,display_name,avatar_url").eq("id",user.id).maybeSingle();
        const payload={
          id:interactionId,interaction_id:interactionId,command_id:command.id,commandName:command.name,
          options,channel_id:channelId,server_id:serverId,
          user:{id:user.id,username:profile?.username||user.email||"user",globalName:profile?.display_name||profile?.username||"User",avatar:profile?.avatar_url||null,bot:false},
          member:{user:{id:user.id},permissions:[]},created_at:new Date().toISOString()
        };
        const {error}=await admin.from("gc_bot_events").insert({bot_id:bot.id,server_id:serverId,event_type:"interactionCreate",payload});
        if(error) return reply({error:error.message},400);
        return reply({accepted:true,interaction_id:interactionId,bot_name:bot.name});
      }
    }

    if (action === "create_bot" || action === "rotate_token" || action === "install_bot" || action === "uninstall_bot" || action === "list_my_bots" || action === "update_official_profile") {
      const user = await signedInUser(req);
      if (!user) return reply({error:"Sign in to manage bots."},401);

      if (action === "create_bot") {
        const name = String(body.name || "").trim().slice(0,64);
        const username = slug(String(body.username || name));
        const description = String(body.description || "").trim().slice(0,400);
        if (name.length < 2 || username.length < 3) return reply({error:"Bot name must be 2+ characters and username 3+ valid characters."},400);
        const token = randomToken();
        const botEmail = "bot+" + crypto.randomUUID() + "@bots.globechat.invalid";
        const { data: created, error: createError } = await admin.auth.admin.createUser({
          email: botEmail, password: randomToken() + "A1!", email_confirm: true,
          user_metadata: { globechat_bot: true, bot_name: name, username, display_name: name }
        });
        if (createError || !created.user) return reply({error:createError?.message || "Could not create bot identity."},400);
        const botId = crypto.randomUUID();
        const {error:botProfileError}=await admin.from("gc_profiles").update({is_bot:true,display_name:name,about:description}).eq("id",created.user.id);
        if(botProfileError){await admin.auth.admin.deleteUser(created.user.id);return reply({error:botProfileError.message},400);}
        const { error } = await admin.from("gc_bots").insert({
          id:botId, owner_id:user.id, bot_user_id:created.user.id, name, username, description,
          token_hash:await sha256(token), token_prefix:token.slice(0,12)
        });
        if (error) {
          await admin.auth.admin.deleteUser(created.user.id);
          return reply({error:error.message},400);
        }
        return reply({bot:{id:botId,name,username,description},token});
      }

      if (action === "list_my_bots") {
        const {data,error}=await admin.from("gc_bots").select("id,name,username,description,avatar_url,enabled,token_prefix,created_at,last_used_at").eq("owner_id",user.id).order("created_at",{ascending:false});
        if(error) return reply({error:error.message},400);
        const bots=data||[];
        if(user.id===OFFICIAL_ADMIN_ID){
          const officialId=await officialBotId();
          if(officialId){
            const {data:p,error:pe}=await admin.from("gc_profiles").select("display_name,username,about,pronouns,status,avatar_url,banner_url,accent_color,custom_status,profile_theme,profile_decoration,profile_effect,profile_nameplate").eq("id",officialId).maybeSingle();
            if(pe) return reply({error:pe.message},400);
            bots.unshift({id:"official",name:p?.display_name||"GlobeChat",username:p?.username||"globechat",description:p?.about||"The official GlobeChat server assistant.",display_name:p?.display_name||"GlobeChat",about:p?.about||"",avatar_url:p?.avatar_url||"",banner_url:p?.banner_url||"",accent_color:p?.accent_color||"#648cff",custom_status:p?.custom_status||"",pronouns:p?.pronouns||"",status:p?.status||"online",profile_theme:p?.profile_theme||"midnight",profile_decoration:p?.profile_decoration||"none",profile_effect:p?.profile_effect||"none",profile_nameplate:p?.profile_nameplate||"classic",enabled:true,official:true});
          }
        }
        return reply({bots});
      }

      if(action==="update_official_profile"){
        if(user.id!==OFFICIAL_ADMIN_ID) return reply({error:"Only the platform owner can edit the official bot profile."},403);
        const botUserId=await officialBotId();
        if(!botUserId) return reply({error:"Official bot has not been initialized yet."},404);
        const display_name=String(body.display_name||"GlobeChat").trim().slice(0,64)||"GlobeChat";
        const about=String(body.about||"").trim().slice(0,300);
        const avatar_url=String(body.avatar_url||"").trim().slice(0,2048);
        const banner_url=String(body.banner_url||"").trim().slice(0,2048);
        const accent_color=/^#[0-9a-fA-F]{6}$/.test(String(body.accent_color||""))?String(body.accent_color):"#648cff";
        const custom_status=String(body.custom_status||"").trim().slice(0,80);
        const pronouns=String(body.pronouns||"").trim().slice(0,32);
        const status=["online","idle","dnd","invisible"].includes(String(body.status||""))?String(body.status):"online";
        const profile_theme=["midnight","ocean","sunset","forest","rose","neon","aurora"].includes(String(body.profile_theme||""))?String(body.profile_theme):"midnight";
        const profile_decoration=["none","halo","crown","orbit","flame","petals","sparkle"].includes(String(body.profile_decoration||""))?String(body.profile_decoration):"none";
        const profile_effect=["none","shimmer","aurora","starlight","embers","pulse"].includes(String(body.profile_effect||""))?String(body.profile_effect):"none";
        const profile_nameplate=["classic","gradient","glass","neon","gold"].includes(String(body.profile_nameplate||""))?String(body.profile_nameplate):"classic";
        if((avatar_url&&!/^https:\/\//i.test(avatar_url))||(banner_url&&!/^https:\/\//i.test(banner_url))) return reply({error:"Avatar and banner must use an https:// URL."},400);
        const {error}=await admin.from("gc_profiles").update({display_name,about,pronouns,status,avatar_url:avatar_url||null,banner_url:banner_url||null,accent_color,custom_status,profile_theme,profile_decoration,profile_effect,profile_nameplate,updated_at:new Date().toISOString()}).eq("id",botUserId);
        if(error) return reply({error:error.message},400);
        return reply({updated:true});
      }

      if (action === "rotate_token") {
        const token=randomToken();
        const {data,error}=await admin.from("gc_bots").update({token_hash:await sha256(token),token_prefix:token.slice(0,12),updated_at:new Date().toISOString()}).eq("id",body.bot_id).eq("owner_id",user.id).select("id").maybeSingle();
        if(error||!data) return reply({error:error?.message||"Bot not found."},404);
        return reply({token});
      }

      const {data:bot}=await admin.from("gc_bots").select("id").eq("id",body.bot_id).eq("owner_id",user.id).maybeSingle();
      if(!bot) return reply({error:"Bot not found or not owned by you."},404);

      if (action === "install_bot") {
        const serverId=String(body.server_id||"");
        if(!await isServerManager(serverId,user.id)) return reply({error:"You need server management permission to install bots."},403);
        const {error}=await admin.from("gc_bot_installations").upsert({bot_id:bot.id,server_id:serverId,installed_by:user.id,permissions:body.permissions||{view_channels:true,send_messages:true,manage_messages:false,manage_channels:false}},{onConflict:"bot_id,server_id"});
        if(error) return reply({error:error.message},400);
        const {data:identity}=await admin.from("gc_bots").select("bot_user_id").eq("id",bot.id).single();
        const {error:memberError}=await admin.from("gc_server_members").upsert({server_id:serverId,user_id:identity.bot_user_id,role:"member"},{onConflict:"server_id,user_id"});
        if(memberError) return reply({error:memberError.message},400);
        return reply({installed:true});
      }

      if (action === "uninstall_bot") {
        const serverId=String(body.server_id||"");
        if(!await isServerManager(serverId,user.id)) return reply({error:"You need server management permission to uninstall bots."},403);
        const {error}=await admin.from("gc_bot_installations").delete().eq("bot_id",bot.id).eq("server_id",serverId);
        if(error) return reply({error:error.message},400);
        return reply({installed:false});
      }

    }

    if (action === "poll_events" || action === "ack_events" || action === "get_bot_identity" || action === "send_message" || action === "edit_message" || action === "list_commands" || action === "list_servers" || action === "register_command" || action === "delete_command") {
      const bot=await botFromRequest(req);
      if(!bot) return reply({error:"Invalid bot token."},401);
      const botId=bot.id;

      if(action==="get_bot_identity"){
        const {data,error}=await admin.from("gc_bots").select("bot_user_id,name,username").eq("id",botId).single();
        if(error||!data) return reply({error:error?.message||"Bot identity not found."},404);
        return reply({bot:{id:data.bot_user_id,name:data.name,username:data.username}});
      }

      if(action==="poll_events"){
        const limit=Math.max(1,Math.min(Number(body.limit)||25,100));
        const {data:events,error}=await admin.from("gc_bot_events").select("id,server_id,event_type,payload,created_at").eq("bot_id",botId).is("delivered_at",null).order("id").limit(limit);
        if(error) return reply({error:error.message},400);
        return reply({events:events||[]});
      }

      if(action==="ack_events"){
        const ids=Array.isArray(body.event_ids)?body.event_ids.slice(0,100):[];
        if(ids.length) {
          const {error}=await admin.from("gc_bot_events").update({delivered_at:new Date().toISOString()}).eq("bot_id",botId).in("id",ids).is("delivered_at",null);
          if(error) return reply({error:error.message},400);
        }
        return reply({acknowledged:ids.length});
      }

      if(action==="delete_command"){
        const commandId=String(body.command_id||"");
        const {error}=await admin.from("gc_bot_commands").delete().eq("id",commandId).eq("bot_id",botId);
        if(error) return reply({error:error.message},400);
        return reply({deleted:true});
      }
      if(action==="register_command"){
        const name=slug(String(body.name||""));
        const description=String(body.description||"").trim().slice(0,100);
        const serverId=body.server_id||null;
        if(!name||!description) return reply({error:"Provide a valid command name and description."},400);
        if(serverId){
          const {data:installation}=await admin.from("gc_bot_installations").select("id").eq("bot_id",botId).eq("server_id",serverId).maybeSingle();
          if(!installation) return reply({error:"Install the bot in this server first."},400);
        }
        let q=admin.from("gc_bot_commands").select("id").eq("bot_id",botId).eq("name",name);
        q=serverId?q.eq("server_id",serverId):q.is("server_id",null);
        const {data:existing}=await q.maybeSingle();
        const values={bot_id:botId,server_id:serverId,name,description,options:Array.isArray(body.options)?body.options.slice(0,10):[],updated_at:new Date().toISOString()};
        const result=existing?await admin.from("gc_bot_commands").update(values).eq("id",existing.id).select().single():await admin.from("gc_bot_commands").insert(values).select().single();
        if(result.error) return reply({error:result.error.message},400);
        return reply({command:result.data});
      }
      if(action==="list_servers"){
        const {data,error}=await admin.from("gc_bot_installations").select("server_id,permissions,created_at,gc_servers(id,name,icon_url)").eq("bot_id",botId);
        if(error) return reply({error:error.message},400);
        return reply({servers:data||[]});
      }

      if(action==="list_commands"){
        let query=admin.from("gc_bot_commands").select("id,name,description,options,server_id").eq("bot_id",botId);
        if(body.server_id) query=query.or("server_id.is.null,server_id.eq."+body.server_id);
        const {data,error}=await query;
        if(error) return reply({error:error.message},400);
        return reply({commands:data||[]});
      }

      if(action==="edit_message"){
        const messageId=String(body.message_id||"");
        const content=String(body.content||"").slice(0,4000);
        const {data:existing}=await admin.from("gc_messages").select("id,channel_id,user_id").eq("id",messageId).maybeSingle();
        if(!existing||existing.user_id!==bot.bot_user_id) return reply({error:"Message not found or not owned by this bot."},404);
        const {data:channel}=await admin.from("gc_channels").select("server_id").eq("id",existing.channel_id).maybeSingle();
        const {data:installation}=await admin.from("gc_bot_installations").select("permissions").eq("bot_id",botId).eq("server_id",channel?.server_id).maybeSingle();
        if(!installation||installation.permissions?.send_messages!==true) return reply({error:"This bot cannot edit messages in that server."},403);
        const {data,error}=await admin.from("gc_messages").update({content,edited_at:new Date().toISOString()}).eq("id",messageId).select("id,channel_id,user_id,content,created_at,edited_at").single();
        if(error) return reply({error:error.message},400);
        return reply({message:data});
      }

      if(action==="send_message"){
        const channelId=String(body.channel_id||"");
        const content=String(body.content||"").slice(0,4000);
        if(!channelId||!content.trim()) return reply({error:"channel_id and message content are required."},400);
        const {data:channel}=await admin.from("gc_channels").select("id,server_id").eq("id",channelId).maybeSingle();
        if(!channel) return reply({error:"Channel not found."},404);
        const {data:installation}=await admin.from("gc_bot_installations").select("permissions").eq("bot_id",botId).eq("server_id",channel.server_id).maybeSingle();
        if(!installation||installation.permissions?.send_messages!==true) return reply({error:"This bot is not allowed to send messages in that server."},403);
        const {data,error}=await admin.from("gc_messages").insert({channel_id:channelId,user_id:bot.bot_user_id,content}).select("id,channel_id,user_id,content,created_at").single();
        if(error) return reply({error:error.message},400);
        return reply({message:data});
      }
    }
    return reply({error:"Unknown bot API action."},400);
  } catch (error) {
    console.error("globechat-bots error",error);
    return reply({error:error instanceof Error?error.message:"Unexpected bot API error."},500);
  }
});
