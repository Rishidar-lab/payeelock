// PayeeLock — web/src/main.tsx — entry (§12). Original by Liena.
import React from 'react';
import { createRoot } from 'react-dom/client';
import App from './App';
import './styles.css';

const root = createRoot(document.getElementById('root') as HTMLElement);
root.render(<App />);
