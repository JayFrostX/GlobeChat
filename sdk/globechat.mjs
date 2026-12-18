// GlobeChat bot SDK — Discord.js-inspired API for GlobeChat, not a Discord gateway client.
export class GlobeChatClient {
  constructor(options={}) {
    this.api=String(options.api||"https://hwfopqsbuibepcafvfvq.supabase.co/functions/v1/globechat-bots").replace(/\/$/,"");
    this.listeners=new Map(); this.token=null; this.running=false; this.polling=false; this.interval=options.pollInterval||1500;
    this.user=null; this.guilds={cache:new Map(),fetch:()=>this.request("list_servers").then(r=>{for(const item of r.servers||[])this.guilds.cache.set(item.server_id,item);return this.guilds.cache;})};
    this.channels={fetch:id=>Promise.resolve({id,send:content=>this.request("send_message",{channel_id:id,content:typeof content==="string"?content:content.content})})};
    this.application={commands:{create:command=>this.request("register_command",command),fetch:serverId=>this.request("list_commands",serverId?{server_id:serverId}:{})}};
  }
  on(name,callback){if(!this.listeners.has(name))this.listeners.set(name,new Set());this.listeners.get(name).add(callback);return this;}
  once(name,callback){const wrapper=(...args)=>{this.off(name,wrapper);callback(...args)};return this.on(name,wrapper);}
  off(name,callback){this.listeners.get(name)?.delete(callback);return this;}
  emit(name,...args){for(const callback of this.listeners.get(name)||[])try{callback(...args)}catch(error){queueMicrotask(()=>{throw error})}}
  async request(action,payload={}) {
    const response=await fetch(this.api,{method:"POST",headers:{"Content-Type":"application/json","x-globechat-bot-token":this.token},body:JSON.stringify({action,...payload})});
    const data=await response.json().catch(()=>({}));
    if(!response.ok)throw new Error(data.error||"GlobeChat API request failed ("+response.status+")");
    return data;
  }
  async login(token) {
    if(!/^gcb_[a-f0-9]{64}$/.test(token))throw new Error("Invalid GlobeChat bot token.");
    this.token=token;this.running=true;
    await this.guilds.fetch();this.emit("ready",this);
    this.poll();return token;
  }
  async poll(){
    if(this.polling||!this.running)return;this.polling=true;
    try{
      while(this.running){
        try{
          const {events=[]}=await this.request("poll_events",{limit:50});
          for(const event of events){
            const payload=event.payload||{};
            const channel=await this.channels.fetch(payload.channel_id);
            const message={...payload,author:{id:payload.user_id,bot:payload.user_id!==this.user?.id},guildId:event.server_id,channel,reply:content=>channel.send(content)};
            this.emit(event.event_type,message);
          }
        }catch(error){this.emit("error",error);await new Promise(resolve=>setTimeout(resolve,Math.min(this.interval*3,10000)));}
        if(this.running)await new Promise(resolve=>setTimeout(resolve,this.interval));
      }
    }finally{this.polling=false;}
  }
  destroy(){this.running=false;this.emit("disconnect");}
}
export default GlobeChatClient;
