import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { AsyncState, ConfirmDialog, StatusChip } from "@/components/Common";
import { ApiError } from "@/lib/api";

describe("StatusChip", () => {
  it("shows the Portuguese label", () => {
    render(<StatusChip group="invoice" value="overdue" />);
    expect(screen.getByText("Vencida")).toBeInTheDocument();
  });
});

describe("AsyncState", () => {
  it("renders loading, error with protocol, empty and content states", () => {
    const { rerender } = render(<AsyncState loading error={null}>conteúdo</AsyncState>);
    expect(screen.getByRole("status")).toBeInTheDocument();

    rerender(<AsyncState loading={false} error={new ApiError(500, "internal_error", "Falhou", {}, "req-9")}>conteúdo</AsyncState>);
    expect(screen.getByText("Falhou")).toBeInTheDocument();
    expect(screen.getByText(/req-9/)).toBeInTheDocument();

    rerender(<AsyncState loading={false} error={null} empty>conteúdo</AsyncState>);
    expect(screen.getByText("Nenhum registro encontrado.")).toBeInTheDocument();

    rerender(<AsyncState loading={false} error={null}>conteúdo</AsyncState>);
    expect(screen.getByText("conteúdo")).toBeInTheDocument();
  });
});

describe("ConfirmDialog", () => {
  it("requires a reason when asked and passes it to the action", async () => {
    const onConfirm = vi.fn().mockResolvedValue(undefined);
    const onClose = vi.fn();
    render(<ConfirmDialog open title="Anular" withReason reasonRequired onClose={onClose} onConfirm={onConfirm} />);
    const button = screen.getByRole("button", { name: "Confirmar" });
    expect(button).toBeDisabled();
    await userEvent.type(screen.getByLabelText(/Motivo/), "  duplicada ");
    await userEvent.click(button);
    expect(onConfirm).toHaveBeenCalledWith("duplicada");
    await waitFor(() => expect(onClose).toHaveBeenCalled());
  });

  it("keeps the dialog open and shows the API error when the action fails", async () => {
    const onClose = vi.fn();
    const onConfirm = vi.fn().mockRejectedValue(new ApiError(409, "invoice_paid", "A fatura já está paga."));
    render(<ConfirmDialog open title="Pagar" onClose={onClose} onConfirm={onConfirm} />);
    await userEvent.click(screen.getByRole("button", { name: "Confirmar" }));
    expect(await screen.findByText("A fatura já está paga.")).toBeInTheDocument();
    expect(onClose).not.toHaveBeenCalled();
  });
});
