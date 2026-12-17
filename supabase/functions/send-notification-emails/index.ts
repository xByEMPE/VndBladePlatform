import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { SMTPClient } from "https://deno.land/x/denomailer@1.6.0/mod.ts"
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.38.4"
import { createHandler } from "./handler.js"

// Correo de los avisos de la campana (notifications.emailed_at). La lógica y las reglas están en handler.js (probado con
// vitest). La llama solo el servidor: pg_cron + pg_net con la service_role (ver docs/PLAN_PRODUCCION.md §8).
//
// Secretos del panel de Supabase (nunca en el repo ni en el chat):
//   SMTP_USERNAME, SMTP_PASSWORD           obligatorios (cuenta de Hostinger)
//   SMTP_HOSTNAME (smtp.hostinger.com), SMTP_PORT (465), SMTP_FROM (= SMTP_USERNAME)
//   PORTAL_URL                             para que los avisos lleven «Abrir en el portal»
//   EMAIL_BATCH_LIMIT (200), EMAIL_MAX_AGE_HOURS (48)
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY los inyecta Supabase.
const createMailer = (env: Record<string, string | undefined>) => {
  const client = new SMTPClient({
    connection: {
      hostname: env.SMTP_HOSTNAME || "smtp.hostinger.com",
      port: Number(env.SMTP_PORT) || 465,
      tls: true,
      auth: { username: env.SMTP_USERNAME ?? "", password: env.SMTP_PASSWORD ?? "" },
    },
  })
  return {
    send: ({ from, to, subject, html, text }: { from: string; to: string; subject: string; html: string; text: string }) =>
      client.send({ from, to, subject, content: text, html }),
    close: () => client.close(),
  }
}

serve(createHandler({
  env: Deno.env.toObject(),
  createClient,
  createMailer,
}))
