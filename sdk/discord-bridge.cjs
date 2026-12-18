const Discord = require("discord.js");
const { EventEmitter } = require("node:events");

const DEFAULT_API="https://hwfopqsbuibepcafvfvq.supabase.co/functions/v1/globechat-bots";
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const asJSON=value=>typeof value?.toJSON==="function"?value.toJSON():value;
const toContent=payload=>{
 const raw=asJSON(payload);
 if(!raw||typeof raw!=="object")return String(raw??"");
 const embed=raw.embeds?.[0]||raw.embed||null;
 if(!embed)return String(raw.content??"");
 const color=typeof embed.color==="number"?"#"+embed.color.toString(16).padStart(6,"0").slice(-6):(embed.color||"#5865f2");
 const rich={type:"rich",author:embed.author?.name||"",title:embed.title||"",description:embed.description||"",url:embed.url||"",image:embed.image?.url||"",footer:embed.footer?.text||"",color};
 return (raw.content?String(raw.content)+"\n":"")+"[[GC_EMBED_V1]]"+JSON.stringify(rich);
};
class Options {
 constructor(values={}){this.values=values}
 get(name){return this.values[name]??null}
 getString(name,required=false){const v=this.get(name);if(required&&v==null)throw Error("Missing required option: "+name);return v==null?null:String(v)}
 getInteger(name,required=false){const v=this.get(name);if(required&&v==null)throw Error("Missing required option: "+name);return v==null?null:Number(v)}
 getNumber(name,required=false){return this.getInteger(name,required)}
 getBoolean(name,required=false){const v=this.get(name);if(required&&v==null)throw Error("Missing required option: "+name);return v==null?null:v===true||v==="true"}
 getUser(name,required=false){const v=this.get(name);if(required&&v==null)throw Error("Missing required option: "+name);return v&&typeof v==="object"?v:v?{id:String(v),username:String(v)}:null}
 getMember(name,required=false){return this.getUser(name,required)}
 getChannel(name,required=false){return this.getUser(name,required)}
 getRole(name,required=false){return this.getUser(name,required)}
}
class GlobeChatClient extends EventEmitter {
 constructor(options={}){
  super();this.on("error",error=>console.error("[GlobeChat bot]",error));this.api=String(options.api||process.env.GLOBECHAT_API_URL||DEFAULT_API).replace(/\/$/,"");
  this.interval=options.pollInterval||1200;this.token=null;this.running=false;this.polling=false;this.user=null;
  this.guilds={cache:new Map(),fetch:async id=>{const {servers=[]}=await this.request("list_servers");for(const row of servers){const d=row.gc_servers||{};this.guilds.cache.set(row.server_id,{id:row.server_id,name:d.name||"Server",iconURL:()=>d.icon_url||null,channels:{cache:new Map()}})}return id?this.guilds.cache.get(id):this.guilds.cache}};
  this.channels={cache:new Map(),fetch:id=>Promise.resolve(this.channel(id))};
  this.application={commands:{
   create:(command,serverId)=>this.request("register_command",{...asJSON(command),server_id:serverId||null}),
   set:async(commands,serverId)=>{const out=[];for(const command of commands||[])out.push(await this.request("register_command",{...asJSON(command),server_id:serverId||null}));return out},
   fetch:async serverId=>(await this.request("list_commands",serverId?{server_id:serverId}:{})).commands||[],
   delete:commandId=>this.request("delete_command",{command_id:commandId})
  }};
 }
 channel(id,guildId=null){
  if(!id)return null;
  if(!this.channels.cache.has(id))this.channels.cache.set(id,{id,guildId,send:async payload=>{
   const {message}=await this.request("send_message",{channel_id:id,content:toContent(payload)});
   return {...message,channel:this.channel(id,guildId),author:this.user,edit:content=>this.request("edit_message",{message_id:message.id,content:toContent(content)})};
  }});
  return this.channels.cache.get(id);
 }
 async request(action,payload={}){
  const response=await fetch(this.api,{method:"POST",headers:{"Content-Type":"application/json","x-globechat-bot-token":this.token},body:JSON.stringify({action,...payload})});
  const data=await response.json().catch(()=>({}));if(!response.ok)throw Error(data.error||"GlobeChat API request failed ("+response.status+")");return data;
 }
 async login(token){
  token=process.env.GLOBECHAT_BOT_TOKEN||token;
  if(!/^gcb_[a-f0-9]{64}$/.test(token))throw Error("Invalid GlobeChat bot token.");
  this.token=token;const {servers=[]}=await this.request("list_servers");
  for(const row of servers){const d=row.gc_servers||{};this.guilds.cache.set(row.server_id,{id:row.server_id,name:d.name||"Server",iconURL:()=>d.icon_url||null,channels:{cache:new Map()}})}
  const {bot}=await this.request("get_bot_identity");this.user={id:bot.id,username:bot.username,globalName:bot.name,bot:true,tag:bot.username};
  this.running=true;this.emit("ready");this.poll();return token;
 }
 async poll(){
  if(this.polling||!this.running)return;this.polling=true;
  try{while(this.running){
   try{
    const {events=[]}=await this.request("poll_events",{limit:50});const acknowledged=[];
    for(const event of events){const p=event.payload||{};
     try{
      if(event.event_type==="interactionCreate"){
       const channel=this.channel(p.channel_id,p.server_id);const interaction={id:p.interaction_id||p.id,commandName:p.commandName,commandId:p.command_id,channelId:p.channel_id,guildId:p.server_id,guild:this.guilds.cache.get(p.server_id)||{id:p.server_id},channel,user:p.user,member:p.member,options:new Options(p.options||{}),replied:false,deferred:false,responseMessage:null,isChatInputCommand:()=>true,isCommand:()=>true,isAutocomplete:()=>false,
        reply:async content=>{interaction.replied=true;interaction.responseMessage=await channel.send(content);return interaction.responseMessage},
        deferReply:async()=>{interaction.deferred=true;return {deferred:true}},
        editReply:async content=>{if(!interaction.responseMessage){interaction.responseMessage=await channel.send(content);return interaction.responseMessage}const r=await this.request("edit_message",{message_id:interaction.responseMessage.id,content:toContent(content)});Object.assign(interaction.responseMessage,r.message||{});return interaction.responseMessage},
        followUp:content=>channel.send(content)};
       for(const listener of this.listeners("interactionCreate"))await listener.call(this,interaction);
      }else if(event.event_type==="messageCreate"){
       const channel=this.channel(p.channel_id,event.server_id);const message={...p,guildId:event.server_id,channel,author:{id:p.user_id,username:p.username||"Member",bot:p.user_id===this.user.id},reply:content=>channel.send(content)};
       for(const listener of this.listeners("messageCreate"))await listener.call(this,message);
      }else for(const listener of this.listeners(event.event_type))await listener.call(this,p);
      acknowledged.push(event.id);
     }catch(error){this.emit("error",error)}
    }
    if(acknowledged.length)await this.request("ack_events",{event_ids:acknowledged});
   }catch(error){this.emit("error",error);await wait(Math.min(this.interval*4,10000))}
   if(this.running)await wait(this.interval);
  }}finally{this.polling=false}
 }
 destroy(){this.running=false;this.emit("disconnect")}
}
class Client {
 constructor(options={}){
  const platform=options.platform||process.env.GLOBECHAT_PLATFORM||"discord";
  return platform==="globechat"?new GlobeChatClient(options):new Discord.Client(options);
 }
}
module.exports={...Discord,Client,GlobeChatClient};
