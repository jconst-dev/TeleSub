"use client";

import AccountCircle from "@mui/icons-material/AccountCircle";
import Assessment from "@mui/icons-material/Assessment";
import Category from "@mui/icons-material/Category";
import Dashboard from "@mui/icons-material/Dashboard";
import History from "@mui/icons-material/History";
import LiveTv from "@mui/icons-material/LiveTv";
import LocalOffer from "@mui/icons-material/LocalOffer";
import ManageAccounts from "@mui/icons-material/ManageAccounts";
import MenuIcon from "@mui/icons-material/Menu";
import NotificationsIcon from "@mui/icons-material/Notifications";
import Payments from "@mui/icons-material/Payments";
import People from "@mui/icons-material/People";
import PlaylistAdd from "@mui/icons-material/PlaylistAdd";
import Receipt from "@mui/icons-material/Receipt";
import Settings from "@mui/icons-material/Settings";
import Subscriptions from "@mui/icons-material/Subscriptions";
import {
  Alert, AppBar, Badge, Box, CircularProgress, Divider, Drawer, IconButton, List, ListItemButton, ListItemIcon,
  ListItemText, Menu, MenuItem, Toolbar, Tooltip, Typography,
} from "@mui/material";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState, type ReactNode } from "react";
import { api } from "@/lib/api";
import { homeFor, useAuth } from "@/lib/auth";
import { label } from "@/lib/format";
import { allowedRoles, NAV } from "./nav";

const ICONS: Record<string, ReactNode> = {
  dashboard: <Dashboard />, account: <AccountCircle />, people: <People />, subscriptions: <Subscriptions />,
  receipt: <Receipt />, payments: <Payments />, tv: <LiveTv />, packs: <Category />, extras: <PlaylistAdd />,
  discount: <LocalOffer />, reports: <Assessment />, notifications: <NotificationsIcon />, accounts: <ManageAccounts />,
  audit: <History />, settings: <Settings />,
};

const DRAWER = 248;

export function AppShell({ children }: { children: ReactNode }) {
  const { user, loading, logout } = useAuth();
  const pathname = usePathname();
  const router = useRouter();
  const [mobileOpen, setMobileOpen] = useState(false);
  const [menuAnchor, setMenuAnchor] = useState<HTMLElement | null>(null);
  const [unread, setUnread] = useState(0);

  useEffect(() => {
    if (!loading && !user) router.replace(`/login?next=${encodeURIComponent(pathname)}`);
  }, [loading, user, pathname, router]);

  useEffect(() => {
    // Notifications are addressed to customers (staff use the audit log).
    if (user?.role !== "customer") return;
    api.get<{ meta: { unread: number } }>("/notifications", { per_page: 1 })
      .then((r) => setUnread(r.meta.unread))
      .catch(() => {});
  }, [user, pathname]);

  if (loading || !user) {
    return (
      <Box sx={{ display: "grid", placeItems: "center", minHeight: "100vh" }}>
        <CircularProgress aria-label="Carregando sessão" />
      </Box>
    );
  }

  const roles = allowedRoles(pathname);
  const forbidden = roles !== null && !roles.includes(user.role);
  const items = NAV.filter((n) => n.roles.includes(user.role) && n.href !== "/seguranca");

  const drawer = (
    <Box>
      <Toolbar>
        <Typography component={Link} href={homeFor(user.role)} variant="h6" sx={{ fontWeight: 700, color: "primary.main", textDecoration: "none" }}>
          TeleSub
        </Typography>
      </Toolbar>
      <Divider />
      <List component="nav" aria-label="Menu principal">
        {items.map((item) => {
          const selected = pathname === item.href || pathname.startsWith(`${item.href}/`);
          return (
            <ListItemButton key={item.href} component={Link} href={item.href} selected={selected}
              aria-current={selected ? "page" : undefined} onClick={() => setMobileOpen(false)}>
              <ListItemIcon sx={{ minWidth: 40 }}>{ICONS[item.icon]}</ListItemIcon>
              <ListItemText primary={item.label} />
            </ListItemButton>
          );
        })}
      </List>
    </Box>
  );

  return (
    <Box sx={{ display: "flex", minHeight: "100vh" }}>
      <a href="#conteudo" className="skip-link">Pular para o conteúdo</a>
      <AppBar position="fixed" color="inherit" elevation={0}
        sx={{ width: { md: `calc(100% - ${DRAWER}px)` }, ml: { md: `${DRAWER}px` }, borderBottom: 1, borderColor: "divider" }}>
        <Toolbar>
          <IconButton edge="start" onClick={() => setMobileOpen(true)} sx={{ mr: 1, display: { md: "none" } }} aria-label="Abrir menu">
            <MenuIcon />
          </IconButton>
          <Box sx={{ flexGrow: 1 }} />
          {user.role === "customer" && (
            <Tooltip title="Notificações">
              <IconButton component={Link} href="/notificacoes" aria-label={`${unread} notificações não lidas`}>
                <Badge badgeContent={unread} color="error" max={99}><NotificationsIcon /></Badge>
              </IconButton>
            </Tooltip>
          )}
          <Tooltip title="Conta">
            <IconButton onClick={(e) => setMenuAnchor(e.currentTarget)} aria-label="Menu da conta" aria-haspopup="menu">
              <AccountCircle />
            </IconButton>
          </Tooltip>
          <Menu anchorEl={menuAnchor} open={!!menuAnchor} onClose={() => setMenuAnchor(null)}>
            <MenuItem disabled sx={{ display: "block", opacity: "1 !important" }}>
              <Typography variant="body2" sx={{ fontWeight: 600 }}>{user.name}</Typography>
              <Typography variant="caption" color="text.secondary">{label("role", user.role)}</Typography>
            </MenuItem>
            <Divider />
            <MenuItem component={Link} href="/seguranca" onClick={() => setMenuAnchor(null)}>Senha e sessões</MenuItem>
            <MenuItem onClick={async () => { setMenuAnchor(null); await logout(); router.replace("/login"); }}>Sair</MenuItem>
          </Menu>
        </Toolbar>
      </AppBar>
      <Box component="nav" sx={{ width: { md: DRAWER }, flexShrink: { md: 0 } }}>
        <Drawer variant="temporary" open={mobileOpen} onClose={() => setMobileOpen(false)} ModalProps={{ keepMounted: true }}
          sx={{ display: { xs: "block", md: "none" }, "& .MuiDrawer-paper": { width: DRAWER } }}>
          {drawer}
        </Drawer>
        <Drawer variant="permanent" open sx={{ display: { xs: "none", md: "block" }, "& .MuiDrawer-paper": { width: DRAWER, boxSizing: "border-box" } }}>
          {drawer}
        </Drawer>
      </Box>
      <Box component="main" id="conteudo" tabIndex={-1} sx={{ flexGrow: 1, minWidth: 0, p: { xs: 2, sm: 3 }, mt: 8 }}>
        <Alert severity="info" variant="outlined" sx={{ mb: 3 }}>
          Ambiente de demonstração: faturas e pagamentos são simulados e não têm valor fiscal ou bancário.
        </Alert>
        {forbidden ? <Alert severity="warning">Você não tem permissão para acessar esta página.</Alert> : children}
      </Box>
    </Box>
  );
}
