package online;

/** a colored rounded box with a text on it (one object, so taps / alpha / visibility just work) */
class OnlineButton extends FlxSpriteGroup
{
	public var bg:FlxSprite;
	public var label:FlxText;

	public function new(w:Int, h:Int, color:Int, str:String, size:Int = 36)
	{
		super();
		bg = OnlineUI.box(w, h, color, 22);
		add(bg);
		label = OnlineUI.text(0, 0, w, str, size);
		label.y = (h - label.height) / 2;
		add(label);
		scrollFactor.set();
	}

	public function setText(s:String):Void
	{
		label.text = s;
		label.y = y + (bg.height - label.height) / 2;
	}
}
