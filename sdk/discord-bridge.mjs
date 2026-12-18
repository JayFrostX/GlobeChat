import { Client as DiscordClient, SlashCommandBuilder, GatewayIntentBits, Partials, Collection } from "discord.js";

const DEFAULT_API = "https://hwfopqsbuibepcafvfvq.supabase.co/functions/v1/globechat-bots";
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const asJSON = value => typeof value?.toJSON === "function" ? value.toJSON() : value;
const embedPayload = payload => {
  const raw = typeof payload?.toJSON === "function" ? payload.toJSON() : payload;
  if (!raw || typeof raw !== "object") return String(raw ?? "");
  const embed = raw.embeds?.[0] || raw.embed || null;
  if (!embed) return String(raw.content ?? "");
  const color = typeof embed.color === "number" ? "#" + embed.color.toString(16).padStart(6,"0").slice(-6) : (embed.color || "#5865f2");
  const rich = {type:"rich",author:embed.author?.name || "",title:embed.title || "",description:embed.description || "",url:embed.url || "",image:embed.image?.url || "",footer:embed.footer?.text || "",color};
  return (raw.content ? String(raw.content) + "\n" : "") + "[[GC_EMBED_V1]]" + JSON.stringify(rich);
};

class GlobeChatOptions {
  constructor(values={}) { this.data=values; }
  get(name) { return this.data[name] ?? null; }
  getString(name, required=false) { const v=this.get(name); if(required&&v==null)throw new Error("Missing required option: "+name); return v==null?null:String(v); }
  getInteger(name, required=false) { const v=this.get(name); if(required&&v==null)throw new Error("Missing required option: "+name); return v==null?null:Number(v); }
  getNumber(name, required=false) { return this.getInteger(name,required); }
  getBoolean(name, required=false) { const v=this.get(name); if(required&&v==null)throw new Error("Missing required option: "+name); return v==null?null:(v===true||v==="true"); }
  getUser(name, required=false) { const v=this.get(name); if(required&&v==null)throw new Error("Missing required option: "+name); return v&&typeof v==="object"?v:(v?{id:String(v),username:String(v)}:null); }
  getMember(name, required=false) { return this.getUser(name,required); }
  getChannel(name, required=false) { return this.getUser(name,required); }
  getRole(name, required=false) { return this.getUser(name,required); }
  get mentionable() { return this; }
}

class GlobeChatMessage {
  constructor(client,payload) {
    Object.assign(this,payload);
    this.client=client;this.id=payload.id;this.content=payload.content||"";
    this.guildId=payload.server_id||payload.guildId||null;
    this.author=payload.author||payload.user||{id:payload.user_id,username:"Member",bot:false};
    this.channelId=payload.channel_id;this.guild=this.guildId?client.guilds.cache.get(this.guildId)||{id:this.guildId}:null;
    this.member=payload.member||null;
    this.channel=client.channel(this.channelId,this.guildId);
  }
  reply(content){return this.channel.send(content);}
  edit(content){return this.client.request("edit_message",{message_id:this.id,content:embedPayload(content)}).then(result=>Object.assign(this,result.message||{}));}
  delete(){return Promise.reject(new Error("Message deletion is not available in the GlobeChat bot API yet."));}
}

class GlobeChatInteraction {
  constructor(client,payload) {
    this.client=client;this.id=payload.interaction_id||payload.id;this.commandName=payload.commandName;
    this.commandId=payload.command_id;this.channelId=payload.channel_id;this.guildId=payload.server_id;
    this.guild=client.guilds.cache.get(this.guildId)||{id:this.guildId};
    this.channel=client.channel(this.channelId,this.guildId);
    this.user=payload.user||{id:"unknown",username:"Member",bot:false};
    this.member=payload.member||{user:this.user};
    this.options=new GlobeChatOptions(payload.options||{});
    this.replied=false;this.deferred=false;this.responseMessage=null;
    this.type=2;this.commandType=1;
  }
  isChatInputCommand(){return true;}
  isCommand(){return true;}
  isAutocomplete(){return false;}
  async reply(content){this.replied=true;this.responseMessage=await this.channel.send(content);return this.responseMessage;}
  async deferReply(){this.deferred=true;return {deferred:true};}
  async editReply(content){
    if(!this.responseMessage){this.replied=true;this.responseMessage=await this.channel.send(content);return this.responseMessage;}
    const text=typeof content==="string"?content:embedPayload(content);
    const result=await this.client.request("edit_message",{message_id:this.responseMessage.id,content:text});
    this.responseMessage=Object.assign(this.responseMessage,result.message||{});return this.responseMessage;
  }
  async followUp(content){return this.channel.send(content);}
  async deleteReply(){if(!this.responseMessage)return null;throw new Error("Deleting bot replies is not available in the GlobeChat API yet.");}
}

export class GlobeChatClient {
  constructor(options={}) {
    this.listeners=new Map();this.on("error",error=>console.error("[GlobeChat bot]",error));this.api=String(options.api||process.env.GLOBECHAT_API_URL||DEFAULT_API).replace(/\/$/,"");
    this.token=null;this.running=false;this.polling=false;this.interval=options.pollInterval||1200;
    this.user=null;this.users={cache:new Map(),fetch:async id=>this.users.cache.get(id)||{id}};
    this.guilds={cache:new Map(),fetch:async id=>{
      const result=await this.request("list_servers");
      for(const row of result.servers||[]){const data=row.gc_servers||{};this.guilds.cache.set(row.server_id,{id:row.server_id,name:data.name||"Server",iconURL:()=>data.icon_url||null,channels:{cache:new Map()}})}
      return id?this.guilds.cache.get(id):this.guilds.cache;
    }};
    this.channels={cache:new Map(),fetch:id=>Promise.resolve(this.channel(id))};
    this.application={commands:{
      create:(command,serverId)=>this.request("register_command",{...asJSON(command),server_id:serverId||null}),
      set:async (commands,serverId)=>{const results=[];for(const command of commands||[])results.push(await this.request("register_command",{...asJSON(command),server_id:serverId||null}));return results;},
      fetch:async serverId=>(await this.request("list_commands",serverId?{server_id:serverId}:{})).commands||[],
      delete:async commandId=>this.request("delete_command",{command_id:commandId})
    }};
    this.commands=this.application.commands;
  }
  channel(id,guildId=null){
    if(!id)return null;
    if(!this.channels.cache.has(id)){
      const channel={id,guildId,send:async payload=>{
        const content=typeof payload==="string"?payload:embedPayload(payload);
        const result=await this.request("send_message",{channel_id:id,content});
        return new GlobeChatMessage(this,{...result.message,author:{id:this.user?.id,username:this.user?.username,bot:true},server_id:guildId});
      }};
      this.channels.cache.set(id,channel);
    }
    return this.channels.cache.get(id);
  }
  on(name,callback){if(!this.listeners.has(name))this.listeners.set(name,new Set());this.listeners.get(name).add(callback);return this;}
  once(name,callback){const wrapper=(...args)=>{this.off(name,wrapper);callback(...args)};return this.on(name,wrapper);}
  off(name,callback){this.listeners.get(name)?.delete(callback);return this;}
  emit(name,...args){for(const callback of this.listeners.get(name)||[])Promise.resolve().then(()=>callback(...args)).catch(error=>{if(name!=="error")this.emit("error",error);});return this.listeners.get(name)?.size||0;}
  async dispatch(name,...args){for(const callback of this.listeners.get(name)||[])await callback(...args);}
  async request(action,payload={}) {
    const response=await fetch(this.api,{method:"POST",headers:{"Content-Type":"application/json","x-globechat-bot-token":this.token},body:JSON.stringify({action,...payload})});
    const data=await response.json().catch(()=>({}));
    if(!response.ok)throw new Error(data.error||"GlobeChat API request failed ("+response.status+")");
    return data;
  }
  async login(token) {
    token=process.env.GLOBECHAT_BOT_TOKEN||token;
    if(!/^gcb_[a-f0-9]{64}$/.test(token))throw new Error("Invalid GlobeChat bot token.");
    this.token=token;
    const {servers=[]}=await this.request("list_servers");
    for(const row of servers){const data=row.gc_servers||{};this.guilds.cache.set(row.server_id,{id:row.server_id,name:data.name||"Server",iconURL:()=>data.icon_url||null,channels:{cache:new Map()}})}
    const {bot}=await this.request("get_bot_identity");
    this.user={id:bot.id,username:bot.username,globalName:bot.name,bot:true,tag:bot.username};
    this.running=true;this.emit("ready");this.poll();return token;
  }
  async poll(){
    if(this.polling||!this.running)return;this.polling=true;
    try{
      while(this.running){
        try{
          const {events=[]}=await this.request("poll_events",{limit:50});
          const acknowledged=[];
          for(const event of events){
            const payload=event.payload||{};
            try{
              if(event.event_type==="interactionCreate")await this.dispatch("interactionCreate",new GlobeChatInteraction(this,payload));
              else if(event.event_type==="messageCreate"){
                const message=new GlobeChatMessage(this,{...payload,server_id:event.server_id,author:{id:payload.user_id,username:payload.username||"Member",bot:payload.user_id===this.user?.id}});
                await this.dispatch("messageCreate",message);
              } else await this.dispatch(event.event_type,payload);
              acknowledged.push(event.id);
            }catch(error){this.emit("error",error);}
          }
          if(acknowledged.length)await this.request("ack_events",{event_ids:acknowledged});
        }catch(error){this.emit("error",error);await wait(Math.min(this.interval*4,10000));}
        if(this.running)await wait(this.interval);
      }
    }finally{this.polling=false;}
  }
  destroy(){this.running=false;this.emit("disconnect");}
}

export class Client {
  constructor(options={}) {
    const platform=options.platform||process.env.GLOBECHAT_PLATFORM||"discord";
    if(platform==="globechat")return new GlobeChatClient(options);
    return new DiscordClient(options);
  }
}

export * from "discord.js";
export { SlashCommandBuilder, GatewayIntentBits, Partials, Collection };
export default Client;

// Shared compatibility layer: Discord mode delegates to discord.js; GlobeChat mode uses the bot API.
