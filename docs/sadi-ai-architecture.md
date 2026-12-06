# Sadi AI — Advanced OpenAI Architecture

## Product scope
Sadi AI is an advanced, Persian-first financial assistant inside Sadi Finance. It supports:
- Conversational Q&A grounded in the user's current financial ledger.
- Debt and installment risk analysis.
- Cash-flow / upcoming-payment forecasts.
- Payment-priority suggestions with explicit assumptions.
- Monthly financial reviews.
- Local conversation continuity on the device.

## Runtime architecture
1. Flutter client builds a minimized financial snapshot from the existing local ledger.
2. The client calls the authenticated Supabase Edge Function `sadi-ai` using the active Supabase Auth session.
3. The Edge Function validates the JWT and request bounds, chooses an approved OpenAI model, and calls the OpenAI Responses API.
4. The Edge Function returns only the generated answer and non-sensitive usage metadata.
5. Conversation history is stored locally in SharedPreferences in the first release. No new finance tables or schema changes are required.

## Model routing
- Everyday chat and short summaries: `gpt-6.2-sol`, medium reasoning.
- Complex debt/risk/forecast/payment-plan analysis: `gpt-6.2-astra`, high reasoning.
- Model IDs are server-side constants; the mobile client cannot select arbitrary models.

## Privacy and security
- OpenAI API key exists only as the Supabase Edge Function secret `OPENAI_API_KEY`; never embed it in APK, GitHub, or Flutter build variables.
- Function requires a valid Supabase user JWT (`verify_jwt=true`) and also resolves the user via Supabase Auth.
- Do not log prompts, financial snapshots, or API keys.
- Strip item IDs, user identity, and item titles from the financial snapshot. Send only the minimum amounts, due dates, categories, and bank labels needed for analysis.
- The UI requires explicit user acknowledgement before any financial snapshot is sent to OpenAI.
- Keep local history on-device. Provide clear-history and privacy reset controls.
- Bound request size, history length, output length, and request timeout.

## Financial correctness
- Outstanding amount is computed as max(amount - paid, 0).
- Payment history is separate from the current outstanding snapshot; never add item.paid and history totals together for the same metric.
- The model is advisory only. It must not claim to execute payments, move money, or modify ledger records.
- Forecasts must identify assumptions and distinguish known scheduled amounts from estimates.

## Rollout
- This feature branch is isolated from the device-confirmed stable branch.
- Do not merge or replace the stable APK until the user tests the new APK.
- First activation requires adding `OPENAI_API_KEY` to Supabase Edge Function Secrets and then deploying the function.
