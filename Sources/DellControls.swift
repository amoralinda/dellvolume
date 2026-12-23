import Foundation

/// Ajustes do menu do Dell lidos e escritos por DDC. Só estão aqui os que o S3225QC obedeceu nos testes.
final class DellControls {
    /// Chamado na thread principal com o valor lido no monitor; `nil` = sem resposta.
    var onChange: ((VCP, Int?) -> Void)?

    func refresh(_ codes: [VCP]) {
        for c in codes {
            DellDDC.queue.async { self.report(c, DellDDC.shared.read(c)?.current) }
        }
    }

    /// Escreve e confere depois: alguns ajustes deixam o monitor sem responder por alguns segundos.
    func set(_ code: VCP, _ value: Int) {
        DellDDC.queue.async {
            _ = DellDDC.shared.write(code, value)
            self.verify(code, value, tries: 14)
        }
    }

    private func verify(_ code: VCP, _ value: Int, tries: Int) {
        DellDDC.queue.asyncAfter(deadline: .now() + 0.5) {
            let now = DellDDC.shared.read(code)?.current
            if now == value || tries <= 1 { return self.report(code, now) }
            self.verify(code, value, tries: tries - 1)
        }
    }

    private func report(_ c: VCP, _ v: Int?) { DispatchQueue.main.async { self.onChange?(c, v) } }
}
