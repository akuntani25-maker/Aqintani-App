import React from 'react';
import ReactDOM from 'react-dom/client';
import './index.css';
import App from './App';

// terapkan tema tersimpan sebelum halaman digambar, di semua halaman (admin, kasir, kanvaser)
try { document.documentElement.classList.toggle('dark', localStorage.getItem('theme') === 'dark'); } catch (e) { /* abaikan */ }

const root = ReactDOM.createRoot(document.getElementById('root'));
root.render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);