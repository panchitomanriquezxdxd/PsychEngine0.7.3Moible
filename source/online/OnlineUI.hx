package online;

import flixel.FlxObject;
import flixel.util.FlxSpriteUtil;

/** Small helpers shared by the online screens and the in-match HUD. */
class OnlineUI
{
	public static inline var COL_GREEN:Int = 0xFF2E9E4F;
	public static inline var COL_RED:Int = 0xFFC0392B;
	public static inline var COL_BLUE:Int = 0xFF2D6CDF;
	public static inline var COL_GRAY:Int = 0xFF6B7280;
	public static inline var COL_ORANGE:Int = 0xFFE08A1E;

	public static function text(x:Float, y:Float, w:Float, str:String, size:Int = 28, align:FlxTextAlign = FlxTextAlign.CENTER):FlxText
	{
		var t = new FlxText(x, y, w, str, size);
		t.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, align, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		t.borderSize = Math.max(1, size / 14);
		t.scrollFactor.set();
		return t;
	}

	/** a text centered on the screen horizontally */
	public static function centered(y:Float, str:String, size:Int = 28):FlxText
	{
		return text(0, y, FlxG.width, str, size, FlxTextAlign.CENTER);
	}

	/** rounded colored box */
	public static function box(w:Int, h:Int, color:Int, radius:Int = 24):FlxSprite
	{
		var s = new FlxSprite();
		s.makeGraphic(w, h, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRoundRect(s, 0, 0, w, h, radius, radius, FlxColor.WHITE);
		s.color = color; // drawn white so `.color = x` on it later gives exactly x
		s.antialiasing = ClientPrefs.data.antialiasing;
		s.scrollFactor.set();
		return s;
	}

	/** a rounded button with a label */
	public static function button(w:Int, h:Int, color:Int, label:String, size:Int = 36):OnlineButton
	{
		return new OnlineButton(w, h, color, label, size);
	}

	/** true on the frame a mouse click / finger touch starts on top of the object */
	public static function tapped(o:FlxObject):Bool
	{
		if (o == null || !o.visible || !o.alive)
			return false;
		var cam:FlxCamera = (o.cameras != null && o.cameras.length > 0) ? o.cameras[0] : FlxG.camera;
		#if (android || ios)
		return TouchUtil.justPressed && TouchUtil.overlaps(o, cam);
		#else
		return FlxG.mouse.justPressed && FlxG.mouse.overlaps(o, cam);
		#end
	}

	/** loads a profile picture of the online server ("default1", "boyfriend"...) into a square of `size` px */
	public static function pfp(id:String, x:Float, y:Float, size:Float):FlxSprite
	{
		var s = new FlxSprite(x, y);
		var key = "online/pfp/profilePicture-" + id;
		if (!Paths.fileExists('images/$key.png', openfl.utils.AssetType.IMAGE))
			key = "online/pfp/profilePicture-default1";
		s.loadGraphic(Paths.image(key));
		s.setGraphicSize(Std.int(size), Std.int(size));
		s.updateHitbox();
		s.antialiasing = ClientPrefs.data.antialiasing;
		s.scrollFactor.set();
		return s;
	}

	public static function pfpOf(profile:Dynamic):String
	{
		try
		{
			if (profile != null && profile.pfp != null)
			{
				var p:String = "" + profile.pfp;
				if (p == "bf")
					p = "boyfriend";
				if (p == "gf")
					p = "girlfriend";
				return p;
			}
		}
		catch (e:Dynamic) {}
		return "default1";
	}

	/** true while a finger / the mouse button is held over the object */
	public static function heldOver(o:FlxObject):Bool
	{
		if (o == null || !o.visible || !o.alive)
			return false;
		var cam:FlxCamera = (o.cameras != null && o.cameras.length > 0) ? o.cameras[0] : FlxG.camera;
		#if (android || ios)
		return TouchUtil.overlaps(o, cam);
		#else
		return FlxG.mouse.overlaps(o, cam);
		#end
	}

	/** the picture the player chose (the server remembers it, this copy is for the home screen) */
	public static var myPfp(get, set):String;

	static function get_myPfp():String
	{
		try
		{
			if (FlxG.save.data.onlinePfp != null)
				return "" + FlxG.save.data.onlinePfp;
		}
		catch (e:Dynamic) {}
		return "default1";
	}

	static function set_myPfp(v:String):String
	{
		try
		{
			FlxG.save.data.onlinePfp = v;
			FlxG.save.flush();
		}
		catch (e:Dynamic) {}
		return v;
	}

	public static function pointerPressed():Bool
	{
		#if (android || ios)
		return TouchUtil.pressed;
		#else
		return FlxG.mouse.pressed;
		#end
	}

	public static function pointerY():Float
	{
		#if (android || ios)
		return TouchUtil.touch != null ? TouchUtil.touch.y : 0;
		#else
		return FlxG.mouse.y;
		#end
	}

	public static function pointerJustPressed():Bool
	{
		#if (android || ios)
		return TouchUtil.justPressed;
		#else
		return FlxG.mouse.justPressed;
		#end
	}

	public static function pointerJustReleased():Bool
	{
		#if (android || ios)
		return TouchUtil.justReleased;
		#else
		return FlxG.mouse.justReleased;
		#end
	}

	public static function sound(name:String, vol:Float = 1.0):Void
	{
		FlxG.sound.play(Paths.sound(name), vol);
	}
}
