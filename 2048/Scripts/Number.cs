using Godot;
using System;
using System.Diagnostics;
using System.Reflection;
using static Godot.WebSocketPeer;

public partial class Number : Sprite2D
{
    private int speed = 98;

    public NumberState State { get; set; } = NumberState.Idle;

    private Vector2 direction = Vector2.Zero;

    private int value = 2;
    public int Value
    {
        get => value;
        set
        {
            this.value = value;
            GetNode<Label>("Value").Text = value.ToString();
        }
    }

    public int NextValue { get; set; } = 2;

    public int X;
    public int Y;

    [Signal]
    public delegate void WinEventHandler();

    public override void _Ready()
    {
        GetNode<AnimationPlayer>("AnimationPlayer").Play("create");
    }

    public override void _Process(double delta)
    {
        if (State == NumberState.Move)
        {
            if (Position != Main.BirthPosition[X, Y])
            {
                Position += direction * speed;
            }
            else
            {
                direction = Vector2.Zero;
                State = NumberState.Idle;
            }
        }
    }

    public void StartMove(Vector2 direction)
    {
        this.direction = direction;
        State = NumberState.Move;
    }

    public void ChangeValue()
    {
        if (Value != NextValue)
        {
            Value = NextValue;
            GetNode<ColorRect>("ColorRect").Color = Main.NumberColors[Value];
            GetNode<AnimationPlayer>("AnimationPlayer").Play("merge");
            if (value == 2048)
            {
                EmitSignal(SignalName.Win);
            }
        }
        State = NumberState.Idle;
    }
}

public enum NumberState
{
    Idle,
    Move,
    Anime,
}
