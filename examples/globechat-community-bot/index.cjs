require("dotenv").config();

const {
  Client,
  GatewayIntentBits,
  EmbedBuilder
} = require("../../sdk/discord-bridge.cjs");

const client = new Client({
  platform: process.env.GLOBECHAT_PLATFORM || "globechat",
  intents: [
    GatewayIntentBits.Guilds,
    GatewayIntentBits.GuildMessages,
    GatewayIntentBits.MessageContent
  ],
  pollInterval: 1200
});

const commands = [
  { name: "help", description: "Show the bot command list" },
  { name: "ping", description: "Check whether the bot is responding" },
  { name: "userinfo", description: "Show information about a user", options: [{ type: 3, name: "user", description: "Username or user ID (optional)", required: false }] },
  { name: "serverinfo", description: "Show information about this server" },
  { name: "8ball", description: "Ask the magic 8-ball a question", options: [{ type: 3, name: "question", description: "Your question", required: true }] },
  { name: "poll", description: "Post a simple text poll", options: [{ type: 3, name: "question", description: "What are you voting on?", required: true }, { type: 3, name: "choices", description: "Choices separated by | (optional)", required: false }] },
  { name: "clear", description: "Clear recent messages (not yet supported by the current bot API)", options: [{ type: 4, name: "amount", description: "Number of messages", required: true }] },
  { name: "announce", description: "Post an announcement as the bot", options: [{ type: 3, name: "message", description: "Announcement text", required: true }] },
  { name: "say", description: "Make the bot post a message", options: [{ type: 3, name: "message", description: "Text the bot should post", required: true }] },
  { name: "welcome", description: "Show the configured welcome message" }
];

const answers = [
  "It is certain.", "Without a doubt.", "You can count on it.",
  "Yes, definitely.", "The outlook is good.", "Ask again later.",
  "Cannot predict that right now.", "Probably not.", "Don't count on it.",
  "Very doubtful."
];

function option(interaction, name) {
  return interaction.options?.getString(name) ?? interaction.options?.getInteger(name) ?? null;
}

function roleName(interaction) {
  const member = interaction.member || {};
  const role = member.role || member.gc_roles?.name || member.roles?.[0]?.name || "";
  return String(role).toLowerCase();
}

function isModerator(interaction) {
  const role = roleName(interaction);
  return ["owner", "admin", "administrator", "moderator"].includes(role) ||
    interaction.member?.permissions?.has?.("Administrator") ||
    interaction.member?.permissions?.has?.("ManageMessages");
}

function clean(value, max = 1800) {
  return String(value ?? "").trim().slice(0, max);
}

async function registerCommands() {
  for (const command of commands) {
    await client.application.commands.create(command);
  }
  console.log(`Registered ${commands.length} GlobeChat commands.`);
}

client.once("ready", async () => {
  console.log(`Connected as ${client.user?.username || "GlobeChat bot"}`);
  try {
    await registerCommands();
  } catch (error) {
    console.error("Command registration failed:", error.message);
  }
});

client.on("interactionCreate", async interaction => {
  if (!interaction.isChatInputCommand()) return;

  try {
    switch (interaction.commandName) {
      case "help": {
        const list = commands.map(command => `**/${command.name}** — ${command.description}`).join("\n");
        await interaction.reply({ embeds: [new EmbedBuilder().setColor(0x3978e8).setTitle("GlobeChat Community Bot").setDescription(list).setFooter({ text: "Some commands require moderator permissions." })] });
        break;
      }
      case "ping":
        await interaction.reply("Pong! The bot is online.");
        break;

      case "userinfo": {
        const target = clean(option(interaction, "user"), 100);
        const user = target
          ? (interaction.guild?.members?.cache?.find?.(member => member.user?.id === target || member.user?.username?.toLowerCase() === target.toLowerCase())?.user || { id: target, username: target })
          : interaction.user;
        await interaction.reply({ embeds: [new EmbedBuilder().setColor(0x3978e8).setTitle("User information").addFields(
          { name: "Username", value: String(user?.username || user?.globalName || "Unknown"), inline: true },
          { name: "User ID", value: String(user?.id || "Unavailable"), inline: true }
        )] });
        break;
      }

      case "serverinfo": {
        const guild = interaction.guild;
        if (!guild) return interaction.reply("This command must be used in a server.");
        await interaction.reply({ embeds: [new EmbedBuilder().setColor(0x3978e8).setTitle(guild.name || "Server information").addFields(
          { name: "Server ID", value: String(guild.id), inline: true },
          { name: "Server", value: String(guild.name || "Unknown"), inline: true }
        )] });
        break;
      }

      case "8ball": {
        const question = clean(option(interaction, "question"), 500);
        if (!question) return interaction.reply("Please provide a question.");
        await interaction.reply(answers[Math.floor(Math.random() * answers.length)]);
        break;
      }

      case "poll": {
        const question = clean(option(interaction, "question"), 500);
        const rawChoices = clean(option(interaction, "choices"), 500);
        if (!question) return interaction.reply("Please provide a poll question.");
        const choices = rawChoices ? rawChoices.split("|").map(value => value.trim()).filter(Boolean).slice(0, 8) : ["Yes", "No"];
        if (choices.length < 2) return interaction.reply("Please provide at least two choices separated by |.");
        const letters = ["🇦", "🇧", "🇨", "🇩", "🇪", "🇫", "🇬", "🇭"];
        await interaction.reply({ embeds: [new EmbedBuilder().setColor(0x3978e8).setTitle("📊 " + question).setDescription(choices.map((choice, index) => `${letters[index]}  ${choice}`).join("\n")).setFooter({ text: "Vote by replying with the letter of your choice." })] });
        break;
      }

      case "clear": {
        if (!isModerator(interaction)) return interaction.reply("You need a moderator or administrator role to use this command.");
        await interaction.reply("Message deletion is not exposed by the current GlobeChat bot API yet, so I can't safely clear channel history. This command will become active when the API supports bulk deletion.");
        break;
      }

      case "announce": {
        if (!isModerator(interaction)) return interaction.reply("You need a moderator or administrator role to use this command.");
        const message = clean(option(interaction, "message"));
        if (!message) return interaction.reply("Please provide announcement text.");
        await interaction.reply({ embeds: [new EmbedBuilder().setColor(0x3978e8).setTitle("📢 Announcement").setDescription(message).setFooter({ text: "Server announcement" })] });
        break;
      }

      case "say": {
        if (!isModerator(interaction)) return interaction.reply("You need a moderator or administrator role to use this command.");
        const message = clean(option(interaction, "message"));
        if (!message) return interaction.reply("Please provide something for the bot to say.");
        // The command response is posted as the bot. The invoking user's identity is not added to the message.
        await interaction.reply(message);
        break;
      }

      case "welcome":
        await interaction.reply("Welcome to the server! We're glad you're here. (Automatic join-triggered welcome messages require member-join events to be enabled by the GlobeChat bot API.)");
        break;

      default:
        await interaction.reply("I don't recognize that command. Try /help.");
    }
  } catch (error) {
    console.error("Command failed:", error);
    try {
      await interaction.reply("Something went wrong while running that command.");
    } catch {}
  }
});

// Prefix commands are included for convenience. GlobeChat slash commands are the primary interface.
client.on("messageCreate", async message => {
  if (message.author?.bot) return;
  if (message.content?.trim() === "!help") {
    await message.reply("Use /help to see my commands.");
  }
});

// The bridge currently dispatches member events if the API supplies them.
// Automatic welcome messages won't fire until the server emits guildMemberAdd.
client.on("guildMemberAdd", async member => {
  const channel = member.systemChannel || member.guild?.systemChannel;
  if (channel) await channel.send(`Welcome to the server, ${member.user?.username || "new member"}! We're glad you're here.`);
});

client.on("error", error => console.error("[Bot error]", error));

const token = process.env.GLOBECHAT_BOT_TOKEN;
if (!token) {
  console.error("Missing GLOBECHAT_BOT_TOKEN. Copy .env.example to .env and add your bot token.");
  process.exit(1);
}

client.login(token).catch(error => {
  console.error("Could not start the GlobeChat bot:", error.message);
  process.exit(1);
});
