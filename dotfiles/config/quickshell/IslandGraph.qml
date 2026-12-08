import QtQuick

// График последних значений 0..100: сетка, сглаженная линия, мягкая заливка и точка на последнем значении.
// Значения идут от старых к новым и прижаты к правому краю, как в виджете «график» (SUPER+W).
Canvas {
  id: g

  property var values: []          // от старых к новым
  property int span: 60            // сколько точек помещается по ширине
  property real maxValue: 100
  property color lineColor: "#d0d0d2"
  property color fillColor: "#c4c4c6"
  property color gridColor: "#2a2a2c"
  property color dotColor: "#d0d0d2"

  // перерисовка не чаще раза в 30 мс, даже если данные и цвета пришли одновременно
  onValuesChanged: repaint.restart()
  onSpanChanged: repaint.restart()
  onWidthChanged: repaint.restart()
  onHeightChanged: repaint.restart()
  onLineColorChanged: repaint.restart()
  onFillColorChanged: repaint.restart()
  onGridColorChanged: repaint.restart()
  Timer { id: repaint; interval: 30; onTriggered: g.requestPaint() }

  onPaint: {
    const ctx = getContext("2d");
    ctx.reset();
    const w = width;
    const h = height;
    if (w < 4 || h < 4) return;

    // сетка: три линии на 25, 50 и 75 %
    ctx.lineWidth = 1;
    ctx.strokeStyle = gridColor.toString();
    for (let k = 1; k < 4; k++) {
      const yy = Math.round(h * k / 4) + 0.5;
      ctx.beginPath();
      ctx.moveTo(0, yy);
      ctx.lineTo(w, yy);
      ctx.stroke();
    }

    const vals = values || [];
    const n = vals.length;
    if (n < 2) return;
    const xs = [];
    const ys = [];
    const padT = 3;
    const padB = h - 3;
    for (let i = 0; i < n; i++) {
      const f = Math.max(0, Math.min(1, (Number(vals[i]) || 0) / maxValue));
      xs.push(w * (i + span - n) / Math.max(1, span - 1));
      ys.push(padB - (padB - padT) * f);
    }

    // линия через середины отрезков: углов нет, значения не «перелетают» заметно
    const curve = function () {
      ctx.moveTo(xs[0], ys[0]);
      for (let i = 1; i < n - 1; i++)
        ctx.quadraticCurveTo(xs[i], ys[i], (xs[i] + xs[i + 1]) / 2, (ys[i] + ys[i + 1]) / 2);
      ctx.lineTo(xs[n - 1], ys[n - 1]);
    };

    // заливка под линией
    const grad = ctx.createLinearGradient(0, 0, 0, h);
    grad.addColorStop(0, Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.30));
    grad.addColorStop(1, Qt.rgba(fillColor.r, fillColor.g, fillColor.b, 0.02));
    ctx.beginPath();
    curve();
    ctx.lineTo(xs[n - 1], h);
    ctx.lineTo(xs[0], h);
    ctx.closePath();
    ctx.fillStyle = grad;
    ctx.fill();

    // сама линия
    ctx.lineWidth = 2;
    ctx.lineJoin = "round";
    ctx.lineCap = "round";
    ctx.strokeStyle = lineColor.toString();
    ctx.beginPath();
    curve();
    ctx.stroke();

    // точка на последнем значении
    ctx.fillStyle = dotColor.toString();
    ctx.beginPath();
    ctx.arc(xs[n - 1], ys[n - 1], 3, 0, 2 * Math.PI);
    ctx.fill();
  }
}
