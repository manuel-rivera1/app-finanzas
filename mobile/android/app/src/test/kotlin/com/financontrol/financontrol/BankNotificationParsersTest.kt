package com.financontrol.financontrol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Every sample below is synthetic. It does not establish physical bank compatibility.
class BankNotificationParsersTest {
    @Test
    fun parsesSyntheticNequiIncomeAndExpense() {
        assertEquals(ParsedBankOperation("income", 12_450), parse(
            CaptureBank.NEQUI, "Nequi: Recibiste \$12.450,00 de Persona de prueba.",
        ))
        assertEquals(ParsedBankOperation("expense", 3_000), parse(
            CaptureBank.NEQUI, "Enviaste COP 3000 a Persona de prueba.",
        ))
    }

    @Test
    fun parsesSyntheticBancolombiaIncomeAndExpense() {
        assertEquals(ParsedBankOperation("income", 15_000), parse(
            CaptureBank.BANCOLOMBIA, "Bancolombia: Te consignaron \$15.000 COP.",
        ))
        assertEquals(ParsedBankOperation("expense", 7_000), parse(
            CaptureBank.BANCOLOMBIA, "Bancolombia: Compraste por \$7.000 en Comercio de prueba.",
        ))
    }

    @Test
    fun parsesSyntheticNuIncomeAndExpense() {
        assertEquals(ParsedBankOperation("income", 20_000), parse(
            CaptureBank.NU, "Nu: Transferencia recibida por COP 20.000 de Persona de prueba.",
        ))
        assertEquals(ParsedBankOperation("expense", 8_900), parse(
            CaptureBank.NU, "Compra aprobada por \$8.900 en Comercio de prueba.",
        ))
    }

    @Test
    fun authenticationWarningsInAnyFieldBlockACandidate() {
        val apparentOperation = "Recibiste \$12.450"
        for (warning in listOf(
            "Tu CÓDIGO de verificación es 123456",
            "Inicio de sesión detectado",
            "Consulta la clave dinámica",
            "Confirma la compra",
            "https://example.test/verificar",
        )) {
            assertNull(parse(CaptureBank.NEQUI, apparentOperation, warning))
        }
    }

    @Test
    fun ignoresAmbiguousUnsupportedAndNonFinalAmounts() {
        for (unsupported in listOf(
            "Tu saldo es \$500.000",
            "Recibiste 50000 puntos",
            "Recibiste \$5.000,50",
            "Recibiste \$5,000",
            "Recibiste \$0",
            "Recibiste \$1.000.000.000.001",
            "Te enviaron \$15.000 de una operación pendiente",
            "Pagaste \$3.500 a Comercio de prueba. Operación reversada.",
        )) {
            assertNull(parse(CaptureBank.NEQUI, unsupported))
        }
        assertNull(parse(CaptureBank.NEQUI, "Recibiste \$5.000", "Recibiste \$7.000"))
        assertNull(parse(CaptureBank.NEQUI, "Recibiste \$5.000", "Enviaste \$5.000"))
        assertEquals(ParsedBankOperation("income", 5_000), parse(
            CaptureBank.NEQUI, "Recibiste \$5.000", "Recibiste \$5.000",
        ))
    }

    @Test
    fun exactPackageAllowlistAndParserSelectionAreIndependent() {
        assertEquals(CaptureBank.NEQUI, CaptureBank.fromPackage("com.nequi.MobileApp"))
        assertEquals(CaptureBank.BANCOLOMBIA, CaptureBank.fromPackage("co.com.bancolombia.personas.superapp"))
        assertEquals(CaptureBank.NU, CaptureBank.fromPackage("com.nu.production"))
        assertNull(CaptureBank.fromPackage("com.nequi.MobileApp.other"))
        assertNull(CaptureBank.fromPackage("com.nequi.mobileapp"))
        assertNull(parse(CaptureBank.NU, "Bancolombia: Te consignaron \$15.000 COP."))
    }

    @Test
    fun captureIdentityIsStableForRepeatedDeliveryAndCarriesOnlyStructuredFields() {
        val operation = ParsedBankOperation("expense", 6_000)
        val dateMs = 1_700_000_000_000L
        val initial = BankCapture.fromNotification("notification-key", CaptureBank.NU, operation, dateMs, dateMs + 1)
        val retry = BankCapture.fromNotification("notification-key", CaptureBank.NU, operation, dateMs, dateMs + 4)
        val nextPayment = BankCapture.fromNotification("another-key", CaptureBank.NU, operation, dateMs, dateMs + 1)
        assertEquals(initial.captureId, retry.captureId)
        assertNotEquals(initial.captureId, nextPayment.captureId)
        assertTrue(Regex("[a-f0-9]{64}").matches(initial.captureId))
        assertEquals(setOf("captureId", "bank", "amount", "type", "dateMs"), initial.toMap().keys)
        assertEquals(dateMs + 1, BankCapture.fromNotification(
            "notification-key", CaptureBank.NU, operation, 0, dateMs + 1,
        ).dateMs)
    }

    private fun parse(bank: CaptureBank, vararg fields: String) =
        BankNotificationParsers.parse(bank, fields.toList())
}
