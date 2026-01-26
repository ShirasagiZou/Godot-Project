using Godot;
using System;
using System.Diagnostics;
using System.Reflection;
using static Godot.WebSocketPeer;

public partial class Number : Sprite2D
{
    private int speed = 49;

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


    public override void _PhysicsProcess(double delta)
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
        Value = NextValue;
        GetNode<ColorRect>("ColorRect").Color = Main.NumberColors[Value];
        State = NumberState.Idle;
    }
}

public enum NumberState
{
    Idle,
    Move,
    Anime,
}
