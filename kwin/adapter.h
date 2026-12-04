#pragma once

#include <QPointF>

namespace KWin
{
class InputDevice;

namespace WindowsPointer
{
bool handlesDevice(InputDevice *device);
bool repeatedScrollEnabled();
QPointF desktopDelta(const QPointF &delta, const QPointF &raw, const QPointF &position, InputDevice *device);
}
}
