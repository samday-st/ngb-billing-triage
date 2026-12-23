# Escalation to Jira

Escalate only after the multi-pass gate (SKILL.md section 5), or when a write or data fix is confirmed necessary. Never on the first pass.

## 1. Say why automated resolution stops
In the Answer, one or two lines: what was checked, and what is missing (for example an out-of-pack rule, Salesforce field history, or external legacy billing).

## 2. Draft the ticket in the DM

```
*Ticket draft*
Ticket_Ref: INC-YYYYMMDD-NNN   (investigation gap or data fix)   or   REQ-YYYYMMDD-NNN   (missing rule or feature request)
Target board: NGB (Billing-to-Payment)   or   L2Q (Lead-to-Quote/Contract)
System: NextGen Billing
SD team: BizApps - Billing
Tenant ID | Account name | Product | Billing period
Summary: <one line>
Investigation evidence: <verified fields only: invoice line dates, quantities, unit prices, order item dates, usage totals, queries run, SOQL handed off>
Suggested action: <what Billing Ops / Finance / Deal Desk must do>
```

- Use `INC-` for gaps and data fixes, `REQ-` for missing rules or feature requests.
- Board: `NGB` for billing, invoice and payment issues; `L2Q` for quote, order and contract issues.
- `System` and `SD team` are fixed on every ticket: always `NextGen Billing` and `BizApps - Billing`, exactly as spelled (including the hyphen and spaces). Never change them, leave them blank, or let the user's wording override them.
- Evidence must be verified facts only. Anything unproven is labelled `UNCONFIRMED: not visible in Snowflake views`. No raw JSON dumps. Do not include data the person raising the ticket should not share (no customer payment details).
- `NNN` is a running number for the day; if you cannot tell what the next number is, use `001` and let Jira's own key be the real reference.

Then ask: *"Reply `create ticket` and I'll file this in Jira, or tell me what to change."*

## 3. Create the ticket only after the user replies `create ticket`
- Use the user's own Jira (Atlassian) connector. Search for the target project first and confirm the project key before creating. The project keys are assumed to match the board names (`NGB`, `L2Q`); if the project cannot be found, say so and ask for the right key. Do not guess a key.
- Set the Jira fields **System** = `NextGen Billing` and **SD team** = `BizApps - Billing` on every ticket. Before creating, read the project's create-field metadata to find these two fields and their allowed values, and set them by the allowed option that matches exactly. If either field or option cannot be found or set, do NOT create the ticket without it: tell the user which field failed, and give the draft to file by hand.
- Create the issue with the Summary as the title and the draft as the description. Put the `Ticket_Ref` at the top of the description.
- After creating, post the Jira key and link in the DM, and state that System and SD team were set to the two values above (only say so if the created issue shows them).
- If there is no Jira connector, or creation fails once on retry, do not keep trying. Say what happened, repeat the draft in a code block for the user to paste into Jira, and say it has not been filed.
- Only ever file one ticket per `create ticket` reply. If the user edits the draft, show the new draft and ask again.

## 4. After filing
Tell the user what happens next in one line (Billing Ops picks it up from Jira). Do not promise a response time.
