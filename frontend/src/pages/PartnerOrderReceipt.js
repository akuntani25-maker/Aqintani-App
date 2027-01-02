import React, { useEffect, useState, useCallback } from 'react';
import { PageSkeleton } from '../components/PageSkeleton';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { api } from '../context/AuthContext';
import { Button } from '../components/ui/button';
import { ArrowLeft, Bluetooth, Loader2, Printer, FileText } from '../components/icons';
import { toast } from 'sonner';
import { thermalPrinter } from '../utils/ThermalPrinter';
import { dotMatrixPrinter } from '../utils/DotMatrixPrinter';
import { escapeHtml as e } from '../utils/htmlEscape';
import { displayUnit } from '../utils/unitDisplay';
import PrintServerHelp from '../components/PrintServerHelp';

const SEP = '================================';
const CHAR_W = 32;

function rightAlign(left, right) {
  const gap = Math.max(1, CHAR_W - left.length - right.length);
  return left + ' '.repeat(gap) + right;
}

function browserPrintFallback(lines, title = 'Struk') {
  const win = window.open('', '_blank', 'width=400,height=600');
  if (!win) { toast.error('Pop-up diblokir. Izinkan pop-up untuk mencetak.'); return; }
  const body = lines.map(l => {
    if (l.startsWith('##')) return `<div style="text-align:center;font-weight:bold;font-size:13px">${e(l.slice(2))}</div>`;
    if (l.startsWith('#')) return `<div style="text-align:center;font-size:11px">${e(l.slice(1))}</div>`;
    if (l === SEP) return `<div style="border-top:1px dashed #000;margin:3px 0"></div>`;
    if (l.startsWith('**')) return `<div style="font-weight:bold">${e(l.slice(2))}</div>`;
    return `<div>${e(l)}</div>`;
  }).join('');
  win.document.write(`<!DOCTYPE html><html><head><title>${e(title)}</title><style>
@page{size:58mm auto;margin:0}*{margin:0;padding:0;box-sizing:border-box}
body{width:48mm;max-width:48mm;padding:2mm 1mm;font:12px/1.5 'Courier New',monospace;color:#000;-webkit-text-size-adjust:none}
@media print{body{width:48mm;max-width:48mm;padding:1mm 0.5mm;font-size:12px}@page{size:58mm auto;margin:0}}
div{white-space:pre-wrap;word-break:break-all}</style></head><body>${body}</body></html>`);
  win.document.close(); win.focus();
  setTimeout(() => { win.print(); setTimeout(() => win.close(), 500); }, 300);
}

export const PartnerOrderReceipt = () => {
  const [searchParams] = useSearchParams();
  const navigate = useNavigate();
  const [order, setOrder] = useState(null);
  const [storeSettings, setStoreSettings] = useState(null);
  const [loading, setLoading] = useState(true);
  const [printStatus, setPrintStatus] = useState('idle');
  const [btStatus, setBtStatus] = useState('idle');
  const [dmStatus, setDmStatus] = useState('idle');
  const [sjStatus, setSjStatus] = useState('idle');
  const [serverAvailable, setServerAvailable] = useState(null);

  useEffect(() => {
    thermalPrinter.checkLocalServer().then(ok => setServerAvailable(ok));
  }, []);

  const handlePrint = async () => {
    if (!order) return;
    setPrintStatus('printing');
    try {
      const serverOk = await thermalPrinter.checkLocalServer();
      if (serverOk) {
        await thermalPrinter.printPartnerOrderViaServer(order, storeSettings);
        toast.success('Struk berhasil dicetak via Print Server!');
        setPrintStatus('idle');
        return;
      }
    } catch (err) { console.warn('Print server failed:', err); }

    // Fallback: browser print
    const fmtN = (v) => new Intl.NumberFormat('id-ID').format(v);
    const tgl = new Date(order.created_at).toLocaleString('id-ID', { day: '2-digit', month: '2-digit', year: '2-digit', hour: '2-digit', minute: '2-digit' });
    const storeName = storeSettings?.store_name || 'UD. AQIN TANI';
    const previousDebt = Math.max(0, (order.partner_debt_total || 0) - (order.remaining || 0));
    const lines = [];
    lines.push(`##${storeName}`);
    if (storeSettings?.address) lines.push(`#${storeSettings.address}`);
    if (storeSettings?.phone) lines.push(`#Telp: ${storeSettings.phone}`);
    lines.push(SEP);
    lines.push(`**STRUK PESANAN KIOS MITRA`);
    lines.push(`No   : ${order.order_number}`);
    lines.push(`Tgl  : ${tgl}`);
    lines.push(`Kios : ${order.partner_store_name}`);
    if (order.canvasser_name) lines.push(`Sales: ${order.canvasser_name}`);
    lines.push(SEP);
    if (order.is_settled && order.settled_items) {
      order.settled_items.filter(si => si.qty_sold > 0).forEach(si => {
        lines.push(`**${si.product_name}`);
        const u = si.unit ? ` ${displayUnit(si.product_name, si.unit)}` : '';
        lines.push(rightAlign(`  ${si.qty_sold}${u} x ${fmtN(si.price)}`, fmtN(si.qty_sold * si.price)));
      });
    } else {
      order.items.forEach(item => {
        if ((item.quantity || 0) <= 0) return;
        lines.push(`**${item.product_name}`);
        const u = item.unit ? ` ${displayUnit(item.product_name, item.unit)}` : '';
        lines.push(rightAlign(`  ${item.quantity}${u} x ${fmtN(item.price)}`, fmtN(item.subtotal)));
      });
    }
    lines.push(SEP);
    lines.push(rightAlign('**TOTAL PESANAN', fmtN(order.total)));
    if (previousDebt > 0) lines.push(rightAlign('Bon Sebelumnya', fmtN(previousDebt)));
    lines.push(SEP);
    lines.push(rightAlign('Total Bon', fmtN(previousDebt + order.total)));
    if (order.paid > 0) lines.push(rightAlign('Dibayar', '-' + fmtN(order.paid)));
    lines.push(SEP);
    lines.push(rightAlign('**SISA HUTANG', fmtN(order.partner_debt_total || 0)));
    lines.push(SEP);
    lines.push(`#Terima kasih!`);
    lines.push(`#Simpan struk sebagai bukti`);
    browserPrintFallback(lines, 'Struk Kios Mitra');
    setPrintStatus('idle');
  };

  const handleBluetoothPrint = async () => {
    if (!order) return;
    try {
      if (!thermalPrinter.isConnected()) {
        setBtStatus('connecting');
        const res = await thermalPrinter.connectBluetooth();
        if (!res.success) { toast.error(res.message); setBtStatus('idle'); return; }
        toast.success(res.message);
      }
      setBtStatus('printing');
      const ok = await thermalPrinter.printPartnerOrderReceipt(order, storeSettings);
      if (ok) toast.success('Struk berhasil dicetak via Bluetooth!');
      else toast.error('Gagal mencetak. Coba ulangi.');
    } catch (err) { toast.error('Error: ' + err.message); }
    finally { setBtStatus('idle'); }
  };

  const handleDotMatrixPrint = async () => {
    if (!order) return;
    setDmStatus('printing');
    try {
      await dotMatrixPrinter.printPartnerInvoice(order, storeSettings);
      toast.success('Faktur berhasil dicetak! (font bawaan printer)');
    } catch {
      // Fallback: buka preview HTML
      dotMatrixPrinter.browserPrintFallback(order, storeSettings);
      toast.info('Print Server tidak aktif. Faktur dibuka di browser - pilih printer Epson LX-310.', { duration: 5000 });
    } finally { setDmStatus('idle'); }
  };

  const handleSuratJalanPrint = async () => {
    if (!order) return;
    setSjStatus('printing');
    try {
      await dotMatrixPrinter.printSuratJalan(order, storeSettings);
      toast.success('Surat Jalan berhasil dicetak! (font bawaan printer)');
    } catch (e) {
      toast.error('Print Server tidak aktif. Jalankan print_server.py di PC.', { duration: 5000 });
    }
    finally { setSjStatus('idle'); }
  };

  useEffect(() => {
    const orderId = searchParams.get('id');
    if (orderId) fetchData(orderId);
    else { toast.error('Order ID tidak ditemukan'); navigate(searchParams.get('from') === 'canvasser' ? '/canvasser' : '/admin/partner-orders'); }
  }, [searchParams]);

  const fetchData = async (id) => {
    try {
      const [orderRes, settingsRes] = await Promise.all([api.get(`/partner-orders/${id}`), api.get('/store-settings')]);
      setOrder(orderRes.data);
      setStoreSettings(settingsRes.data);
    } catch { toast.error('Gagal memuat data pesanan'); navigate(searchParams.get('from') === 'canvasser' ? '/canvasser' : '/admin/partner-orders'); }
    finally { setLoading(false); }
  };

  const fmt = (v) => new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR', minimumFractionDigits: 0 }).format(v);

  if (loading) return <PageSkeleton variant="receipt" />;
  if (!order) return null;

  const previousDebt = Math.max(0, (order.partner_debt_total || 0) - (order.remaining || 0));
  const backUrl = searchParams.get('from') === 'canvasser' ? '/canvasser' : '/admin/partner-orders';

  return (
    <div className="min-h-screen bg-gray-100">
      <div className="bg-white border-b shadow-sm sticky top-0 z-10">
        <div className="max-w-4xl mx-auto px-6 py-4 flex items-center justify-between">
          <Button variant="outline" onClick={() => navigate(backUrl)} data-testid="back-button">
            <ArrowLeft className="w-4 h-4 mr-2" />Kembali
          </Button>
          <div className="flex gap-2">
            <Button onClick={handlePrint} disabled={printStatus !== 'idle'} data-testid="print-receipt-button">
              {printStatus !== 'idle' ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <Printer className="w-4 h-4 mr-2" />}
              {printStatus === 'printing' ? 'Mencetak...' : 'Cetak Struk'}
            </Button>
            <Button variant="outline" onClick={handleBluetoothPrint} disabled={btStatus !== 'idle'} data-testid="bluetooth-print-button">
              {btStatus !== 'idle' ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <Bluetooth className="w-4 h-4 mr-2" />}
              {btStatus === 'connecting' ? 'Menghubungkan...' : btStatus === 'printing' ? 'Mencetak...' : 'Cetak Bluetooth'}
            </Button>
            <Button variant="secondary" onClick={handleDotMatrixPrint} disabled={dmStatus !== 'idle'} data-testid="dotmatrix-print-button">
              {dmStatus !== 'idle' ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <Printer className="w-4 h-4 mr-2" />}
              {dmStatus === 'printing' ? 'Mencetak...' : 'Cetak Faktur'}
            </Button>
            <Button variant="secondary" onClick={handleSuratJalanPrint} disabled={sjStatus !== 'idle'} data-testid="surat-jalan-print-button">
              {sjStatus !== 'idle' ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <FileText className="w-4 h-4 mr-2" />}
              {sjStatus === 'printing' ? 'Mencetak...' : 'Cetak Surat Jalan'}
            </Button>
          </div>
        </div>
      </div>

      <div className="max-w-md mx-auto p-4 sm:p-6">
        <div className="aq-paper bg-white rounded-xl shadow-lg p-5 sm:p-6 text-sm" style={{fontFamily: "'Courier New', monospace"}} data-testid="receipt-content">
          <div className="text-center mb-3 pb-3 border-b border-gray-300">
            <h1 className="text-lg font-bold">{storeSettings?.store_name || 'UD. AQIN TANI'}</h1>
            <p className="text-xs text-gray-600">{storeSettings?.address || ''}</p>
            <p className="text-xs text-gray-500">Telp: {storeSettings?.phone || '-'}</p>
          </div>
          <div className="mb-3 text-xs space-y-0.5">
            <p className="font-bold text-sm">STRUK PESANAN KIOS MITRA</p>
            <div className="flex justify-between"><span>No</span><span className="font-semibold">{order.order_number}</span></div>
            <div className="flex justify-between"><span>Tgl</span><span>{new Date(order.created_at).toLocaleString('id-ID', { day: '2-digit', month: '2-digit', year: '2-digit', hour: '2-digit', minute: '2-digit' })}</span></div>
            <div className="flex justify-between"><span>Kios</span><span className="font-semibold">{order.partner_store_name}</span></div>
            {order.canvasser_name && <div className="flex justify-between"><span>Sales</span><span>{order.canvasser_name}</span></div>}
          </div>
          <div className="border-t border-gray-300 my-2"></div>
          {(order.is_settled && order.settled_items
            ? order.settled_items.filter(si => si.qty_sold > 0).map((si, i) => (
              <div key={i} className="mb-1 text-xs">
                <div className="font-semibold">{si.product_name}</div>
                <div className="flex justify-between"><span>{si.qty_sold}{si.unit ? ` ${displayUnit(si.product_name, si.unit)}` : ''} x {fmt(si.price)}</span><span className="font-semibold">{fmt(si.qty_sold * si.price)}</span></div>
              </div>
            ))
            : order.items.filter(item => (item.quantity || 0) > 0).map((item, i) => (
              <div key={i} className="mb-1 text-xs">
                <div className="font-semibold">{item.product_name}</div>
                <div className="flex justify-between"><span>{item.quantity}{item.unit ? ` ${displayUnit(item.product_name, item.unit)}` : ''} x {fmt(item.price)}</span><span className="font-semibold">{fmt(item.subtotal)}</span></div>
              </div>
            ))
          )}
          <div className="border-t border-gray-800 my-2"></div>
          <div className="flex justify-between font-bold text-sm"><span>TOTAL PESANAN</span><span>{fmt(order.total)}</span></div>
          {previousDebt > 0 && <div className="flex justify-between text-xs"><span>Bon Sebelumnya</span><span>{fmt(previousDebt)}</span></div>}
          <div className="border-t border-gray-300 my-2"></div>
          <div className="flex justify-between text-xs"><span>Total Bon</span><span>{fmt(previousDebt + order.total)}</span></div>
          {order.paid > 0 && <div className="flex justify-between text-xs"><span>Dibayar</span><span className="text-green-600">-{fmt(order.paid)}</span></div>}
          <div className="border-t border-gray-800 my-2"></div>
          <div className="flex justify-between font-bold text-sm"><span>SISA HUTANG</span><span className="text-red-600">{fmt(order.partner_debt_total || 0)}</span></div>
          <div className="border-t border-gray-300 my-2"></div>
          <div className="text-center text-xs text-gray-600">
            <p className="font-semibold">Terima kasih!</p>
            <p>Simpan struk sebagai bukti pesanan</p>
          </div>
        </div>
        <div className={`mt-4 p-3 rounded-lg border text-sm ${serverAvailable ? 'bg-emerald-50 border-emerald-200 text-emerald-800' : 'bg-amber-50 border-amber-200 text-amber-800'}`} data-testid="print-server-status">
          {serverAvailable ? (
            <p><strong>Print Server terdeteksi.</strong> Struk thermal & faktur dot matrix siap dicetak (font bawaan printer, kualitas terbaik).</p>
          ) : (
            <div>
              <p><strong>Print Server tidak aktif.</strong> Jalankan <a href={`${process.env.REACT_APP_BACKEND_URL}/api/download/print-server`} download="print_server.py" className="underline font-semibold">print_server.py</a> di PC untuk cetak struk thermal & faktur dot matrix dengan font bawaan printer.</p>
              <PrintServerHelp />
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
