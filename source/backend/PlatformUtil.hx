package backend;

/*
	Trimmed port of the VS DAVE platform util (chromasen / Erizur).
	Only the window transparency helper is needed here, used by the
	"corrupted-file" character popup windows in PlayState.

	Windows: requires the Windows SDK to compile.
*/
#if windows
@:cppFileCode('#include <windows.h>
#include <winuser.h>
#pragma comment(lib, "User32.lib")')
#end
class PlatformUtil
{
	#if windows
	@:functionCode('
		HWND hWnd = FindWindowA(NULL, title.utf8_str());
		if (hWnd == NULL) hWnd = GetActiveWindow();
		if (hWnd == NULL) return 0;
		res = SetWindowLong(hWnd, GWL_EXSTYLE, GetWindowLong(hWnd, GWL_EXSTYLE) | WS_EX_LAYERED);
		if (res)
		{
			SetLayeredWindowAttributes(hWnd, RGB(1, 1, 1), 0, LWA_COLORKEY);
		}
	')
	#end
	/**
	 * Makes every pixel that is exactly RGB(1, 1, 1) fully transparent (and click-through)
	 * on the top-level window with the given title. Falls back to the active window when
	 * no window with that title exists. Only does something on Windows, otherwise returns 0.
	 */
	static public function makeWindowTransparent(title:String = "", res:Int = 0):Int
	{
		return res;
	}
}
