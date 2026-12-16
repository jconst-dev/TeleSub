export const dynamic = "force-dynamic";

/** Liveness of the Next.js server itself (the API has /api/v1/health/*). */
export function GET() {
  return Response.json({ status: "ok" });
}
