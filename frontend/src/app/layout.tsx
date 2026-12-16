import type { Metadata, Viewport } from "next";
import { headers } from "next/headers";
import { AppRouterCacheProvider } from "@mui/material-nextjs/v16-appRouter";
import { Providers } from "./providers";
import "./globals.css";

export const metadata: Metadata = {
  title: { default: "TeleSub", template: "%s · TeleSub" },
  description: "Gestão de assinaturas de TV: clientes, catálogo, contratos e faturamento de demonstração.",
  robots: { index: false, follow: false },
};

export const viewport: Viewport = { width: "device-width", initialScale: 1, themeColor: "#5A52E0" };

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  // Set by src/proxy.ts; reading it also makes every page render per request.
  const nonce = (await headers()).get("x-nonce") ?? undefined;
  return (
    <html lang="pt-BR">
      <body>
        <AppRouterCacheProvider options={{ key: "mui", nonce }}>
          <Providers>{children}</Providers>
        </AppRouterCacheProvider>
      </body>
    </html>
  );
}
