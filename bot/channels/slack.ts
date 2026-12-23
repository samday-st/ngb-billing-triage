import type { ChannelDefinition } from "@grok/agent-sdk/channels";
import { slackChannel, type SlackChannelState } from "@grok/agent-sdk/channels/slack";

/**
 * Slack DMs and @mentions.
 * Mint the app with: agent-sdk slack create --dir . --name "NGB Billing Triage"
 * Reads NGB_BILLING_TRIAGE_SLACK_BOT_TOKEN and NGB_BILLING_TRIAGE_SLACK_APP_TOKEN.
 */
const channel: ChannelDefinition<SlackChannelState> = slackChannel({
  envPrefix: "NGB_BILLING_TRIAGE",
  reply: {
    mode: "post",
    status: {
      reasoning: true,
      tools: true,
      idle: [
        "Checking the request...",
        "Looking up billing data...",
        "Applying NGB rules...",
      ],
    },
  },
  suggestedPromptsTitle: "Try asking",
  suggestedPrompts: [
    {
      title: "Help",
      message: "help",
    },
    {
      title: "Invoice check",
      message:
        "Why does invoice INV-12345 look wrong for tenant 1234567 in Dec-2025?",
    },
    {
      title: "Missing charge",
      message:
        "Tenant 1234567 — Marketing Pro advance looks missing for Dec-2025",
    },
  ],
});

export default channel;
