import { defineEval, includes } from "@grok/agent-sdk/evals";

export default defineEval({
  tags: ["smoke"],
  description: "Help reply explains how to ask a billing triage question.",
  async test(t) {
    await t.send("help");
    t.succeeded();
    t.check(t.reply, includes(/tenant/i));
  },
});
