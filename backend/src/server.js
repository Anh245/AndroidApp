import { runDue } from "./modules/finance/finance.service.js";
import { createPrismaClient } from "./prisma.js";
import { createApp } from "./app.js";

const prisma = createPrismaClient();
await prisma.$queryRaw`SELECT 1`;
const port = Number(process.env.PORT || 3000);
const server = createApp(prisma).listen(port, "0.0.0.0", () => {
  console.log(`Expense API listening on http://localhost:${port}`);
});

let processing = false;
async function processRecurring() {
  if (processing) return;
  processing = true;
  try { await runDue(prisma); }
  catch (error) { console.error("Recurring processing failed:", error.message); }
  finally { processing = false; }
}
await processRecurring();
const recurringTimer = setInterval(processRecurring, 60_000);
recurringTimer.unref();

for (const signal of ["SIGINT", "SIGTERM"])
  process.on(signal, () =>
    server.close(async () => {
      clearInterval(recurringTimer);
      await prisma.$disconnect();
      process.exit(0);
    }),
  );
