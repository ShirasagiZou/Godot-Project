using Godot;
using System.Collections.Generic;

public partial class Main : Node
{

    [Export]
    private PackedScene numberScene;

    internal int RectLength = 180;
    internal int Bordwidth = 16;
    internal static Vector2[,] BirthPosition = new Vector2[4, 4];
    internal static Dictionary<int, Color> NumberColors = new Dictionary<int, Color>()
    {
        {2,new Color(0.933f, 0.894f, 0.855f)},
        {4,new Color(0.929f, 0.878f, 0.784f)},
        {8,new Color(0.949f, 0.694f, 0.475f)},
        {16,new Color(0.961f, 0.584f, 0.388f)},
        {32,new Color(0.965f, 0.486f, 0.373f)},
        {64,new Color(0.965f, 0.369f, 0.231f)},
        {128,new Color(0.929f, 0.812f, 0.447f)},
        {256,new Color(0.929f, 0.8f, 0.38f)},
        {512,new Color(0.929f, 0.784f, 0.314f)},
        {1024,new Color(0.93f, 0.713f, 0.0f)},
        {2048,new Color(1.0f, 0.79f, 0.1f)},
    };
    internal Number[,] Numbers = new Number[4, 4];

    private Vector2 direction = Vector2.Zero;

    private MainState state = MainState.Idle;

    // Called when the node enters the scene tree for the first time.
    public override void _Ready()
    {
        GetNode<Label>("ResultLabel").Hide();
        CreateBirthPosition();
        CreateNumber();
        CreateNumber();
    }

    private bool changed = false;
    private bool isEnd = false;
    public override void _Process(double delta)
    {
        if (isEnd)
        {
            return;
        }

        switch (state)
        {
            case MainState.Idle:
                CheckInput();
                if (direction != Vector2.Zero)
                {
                    state = state.Next();
                    changed = CalculateMoveNumbers();
                    MoveNumbers();
                }
                break;
            case MainState.Moving:
                if (CheckNumbersIdle())
                {
                    state = state.Next();
                }
                break;
            case MainState.CalculateAndRemove:
                changed = CalculateNumbers() || changed;
                MoveNumbers();
                state = state.Next();
                break;
            case MainState.ReMoving:
                if (CheckNumbersIdle())
                {
                    state = state.Next();
                }
                break;
            case MainState.ChangeValue:
                ChangeNumbersValue();
                state = state.Next();
                break;
            case MainState.Changing:
                if (CheckNumbersIdle())
                {
                    bool die = true;
                    direction = Vector2.Zero;
                    if (changed)
                    {
                        CreateNumber();
                        changed = false;
                        die = false;
                    }
                    else
                    {
                        foreach (var item in Numbers)
                        {
                            if (item == null)
                            {
                                die = false;
                                break;
                            }
                        }
                    }
                    if (die)
                    {
                        isEnd = true;
                        var label = GetNode<Label>("ResultLabel");
                        label.Text = "You Die!";
                        RemoveChild(label);
                        AddChild(label);
                        label.Show();
                    }
                    else
                        state = state.Next();
                }
                break;
            default:
                break;
        }
    }

    private void CheckInput()
    {
        if (Input.IsActionJustPressed("move_right"))
        {
            direction = Vector2.Right;
        }
        if (Input.IsActionJustPressed("move_left"))
        {
            direction = Vector2.Left;
        }
        if (Input.IsActionJustPressed("move_up"))
        {
            direction = Vector2.Up;
        }
        if (Input.IsActionJustPressed("move_down"))
        {
            direction = Vector2.Down;
        }
    }

    private bool CheckNumbersIdle()
    {
        bool idle = true;
        foreach (var item in Numbers)
        {
            if (item != null && item.State != NumberState.Idle)
            {
                idle = false;
            }
        }
        return idle;
    }

    private void CreateBirthPosition()
    {
        for (int i = 0; i < 4; i++)
        {
            for (int j = 0; j < 4; j++)
            {
                BirthPosition[i, j] = new Vector2(Bordwidth + RectLength / 2 + j * (RectLength + Bordwidth),
                    100 + Bordwidth + RectLength / 2 + i * (RectLength + Bordwidth));
                Numbers[i, j] = null;
            }
        }
    }

    private void CreateNumber(int i, int j)
    {
        var number = numberScene.Instantiate<Number>();
        number.Position = BirthPosition[i, j];
        number.X = i;
        number.Y = j;
        number.Value = 2;
        number.Win += Number_Win;
        Numbers[i, j] = number;
        AddChild(number);

    }

    private void Number_Win()
    {
        isEnd = true;
        var label = GetNode<Label>("ResultLabel");
        label.Text = "Win!";
        RemoveChild(label);
        AddChild(label);
        label.Show();
    }

    private void CreateNumber()
    {
        int i, j;
        do
        {
            i = GD.RandRange(0, 3);
            j = GD.RandRange(0, 3);
        }
        while (Numbers[i, j] != null);
        CreateNumber(i, j);
    }

    private bool CalculateNumbers()
    {
        bool changed = false;
        switch (direction.Normalized())
        {
            case var v when v == Vector2.Right:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 0; j < 4; j++)
                    {
                        if (Numbers[i, j] != null)
                        {
                            group.Add(Numbers[i, j]);
                            Numbers[i, j] = null;
                        }
                    }
                    var result = RecalculateSingleNumbers(group);
                    result.Reverse();
                    int k = 3;
                    if (result.Count != group.Count)
                    {
                        changed = true;
                    }
                    foreach (Number number in result)
                    {
                        Numbers[i, k] = number;
                        number.X = i;
                        number.Y = k;
                        k--;
                    }
                }
                break;
            case var v when v == Vector2.Left:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 3; j >= 0; j--)
                    {
                        if (Numbers[i, j] != null)
                        {
                            group.Add(Numbers[i, j]);
                            Numbers[i, j] = null;
                        }
                    }
                    var result = RecalculateSingleNumbers(group);
                    result.Reverse();
                    int k = 0;
                    if (result.Count != group.Count)
                    {
                        changed = true;
                    }
                    foreach (Number number in result)
                    {
                        Numbers[i, k] = number;
                        number.X = i;
                        number.Y = k;
                        k++;
                    }
                }

                break;
            case var v when v == Vector2.Down:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 0; j < 4; j++)
                    {
                        if (Numbers[j, i] != null)
                        {
                            group.Add(Numbers[j, i]);
                            Numbers[j, i] = null;
                        }
                    }
                    var result = RecalculateSingleNumbers(group);
                    result.Reverse();
                    int k = 3;
                    if (result.Count != group.Count)
                    {
                        changed = true;
                    }
                    foreach (Number number in result)
                    {
                        Numbers[k, i] = number;
                        number.X = k;
                        number.Y = i;
                        k--;
                    }
                }
                break;
            case var v when v == Vector2.Up:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 3; j >= 0; j--)
                    {
                        if (Numbers[j, i] != null)
                        {
                            group.Add(Numbers[j, i]);
                            Numbers[j, i] = null;
                        }
                    }
                    var result = RecalculateSingleNumbers(group);
                    result.Reverse();
                    int k = 0;
                    if (result.Count != group.Count)
                    {
                        changed = true;
                    }
                    foreach (Number number in result)
                    {
                        Numbers[k, i] = number;
                        number.X = k;
                        number.Y = i;
                        k++;
                    }
                }
                break;
        }
        return changed;
    }

    private bool CalculateMoveNumbers()
    {
        bool changed = false;
        switch (direction.Normalized())
        {
            case var v when v == Vector2.Right:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 0; j < 4; j++)
                    {
                        if (Numbers[i, j] != null)
                        {
                            group.Add(Numbers[i, j]);
                            Numbers[i, j] = null;
                        }
                    }
                    group.Reverse();
                    int k = 3;
                    foreach (Number number in group)
                    {
                        if (number.X != i || number.Y != k)
                        {
                            changed = true;
                        }
                        Numbers[i, k] = number;
                        number.X = i;
                        number.Y = k;
                        k--;
                    }
                }
                break;
            case var v when v == Vector2.Left:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 3; j >= 0; j--)
                    {
                        if (Numbers[i, j] != null)
                        {
                            group.Add(Numbers[i, j]);
                            Numbers[i, j] = null;
                        }
                    }
                    group.Reverse();
                    int k = 0;
                    foreach (Number number in group)
                    {
                        if (number.X != i || number.Y != k)
                        {
                            changed = true;
                        }
                        Numbers[i, k] = number;
                        number.X = i;
                        number.Y = k;
                        k++;
                    }
                }

                break;
            case var v when v == Vector2.Down:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 0; j < 4; j++)
                    {
                        if (Numbers[j, i] != null)
                        {
                            group.Add(Numbers[j, i]);
                            Numbers[j, i] = null;
                        }
                    }
                    group.Reverse();
                    int k = 3;
                    foreach (Number number in group)
                    {
                        if (number.X != k || number.Y != i)
                        {
                            changed = true;
                        }
                        Numbers[k, i] = number;
                        number.X = k;
                        number.Y = i;
                        k--;
                    }
                }
                break;
            case var v when v == Vector2.Up:
                for (int i = 0; i < 4; i++)
                {
                    List<Number> group = new List<Number>();
                    for (int j = 3; j >= 0; j--)
                    {
                        if (Numbers[j, i] != null)
                        {
                            group.Add(Numbers[j, i]);
                            Numbers[j, i] = null;
                        }
                    }
                    group.Reverse();
                    int k = 0;
                    foreach (Number number in group)
                    {
                        if (number.X != k || number.Y != i)
                        {
                            changed = true;
                        }
                        Numbers[k, i] = number;
                        number.X = k;
                        number.Y = i;
                        k++;
                    }
                }
                break;

        }
        return changed;
    }

    private List<Number> RecalculateSingleNumbers(List<Number> numbers)
    {
        var values = new List<Number>(numbers);
        if (values.Count <= 1)
        {
            return values;
        }
        List<Number> preDelete = new List<Number>();
        for (int i = values.Count - 1; i > 0; i--)
        {
            if (values[i].NextValue == values[i - 1].NextValue)
            {
                values[i - 1].NextValue = values[i - 1].NextValue * 2;
                preDelete.Add(values[i]);
                GetNode<ScoreLabel>("ScoreLabel").AddScore(values[i - 1].NextValue);
                i--;
                continue;
            }
        }
        preDelete.ForEach(n =>
        {
            values.Remove(n);
            n.QueueFree();
        });
        return values;
    }

    private void MoveNumbers()
    {
        foreach (var number in Numbers)
        {
            if (number != null)
            {
                number.StartMove(direction);
            }
        }
    }

    private void ChangeNumbersValue()
    {
        foreach (var number in Numbers)
        {
            if (number != null)
            {
                number.ChangeValue();
            }
        }
    }
}

public enum MainState
{
    Idle,
    Moving,
    CalculateAndRemove,
    ReMoving,
    ChangeValue,
    Changing,
    Win,
    Die,
}

public static class EnumExtension
{
    public static MainState Next(this MainState state)
    {
        return state switch
        {
            MainState.Idle => MainState.Moving,
            MainState.Moving => MainState.CalculateAndRemove,
            MainState.CalculateAndRemove => MainState.ReMoving,
            MainState.ReMoving => MainState.ChangeValue,
            MainState.ChangeValue => MainState.Changing,
            MainState.Changing => MainState.Idle,
            _ => MainState.Idle,
        };
    }
}
