// PayeeLock — web/src/App.tsx — Screen navigation (4 screens, prompt §12). Original by Liena.
import { useState } from 'react';
import PayeeRegistrationScreen from './screens/PayeeRegistrationScreen';
import InvoiceBuilderScreen from './screens/InvoiceBuilderScreen';
import PaymentConsoleScreen from './screens/PaymentConsoleScreen';
import PaymentReceiptScreen from './screens/PaymentReceiptScreen';
import { AEVUM_TESTNET, NOTES } from './demo';

const SCREENS = ['Payee Registration', 'Invoice Builder', 'Payment Console', 'Payment Receipt'];

export default function App() {
  const [screen, setScreen] = useState(0);
  return (
    <div className="app">
      <header className="topbar">
        <h1>PayeeLock — Aevum Payment Console</h1>
        <div className="banner banner-testnet" data-testid="network-banner">
          {NOTES.networkBanner} — chainId {AEVUM_TESTNET.chainId} ({AEVUM_TESTNET.chainName})
        </div>
        <nav className="tabs" aria-label="Screens">
          {SCREENS.map((name, i) => (
            <button
              key={name}
              className={`tab ${screen === i ? 'active' : ''}`}
              aria-selected={screen === i}
              onClick={() => setScreen(i)}
            >
              {i + 1}. {name}
            </button>
          ))}
        </nav>
      </header>
      <main className="main">
        {screen === 0 && <PayeeRegistrationScreen />}
        {screen === 1 && <InvoiceBuilderScreen />}
        {screen === 2 && <PaymentConsoleScreen />}
        {screen === 3 && <PaymentReceiptScreen />}
      </main>
      <footer className="footer">
        PayeeLock — Aevum Builder Challenge #1 — Confirmation of Payee MVP. Testnet-only. Original code by Liena.
      </footer>
    </div>
  );
}
