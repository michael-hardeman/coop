with Coop_Commands; use Coop_Commands;
with Coop_Units;    use Coop_Units;

package body Coop_Secrets is

   function Valid_Name (Name : Str) return Boolean is
      begin
         if Name'Length not in 1..MAX_NAME or else not Is_Alphanumeric (Name (Name'First)) then return False; end if;
         for Item of Name loop
            if not (Is_Alphanumeric (Item) or Item in '_' | '-' | '.') then return False; end if;
         end loop;
         return True;
      end;

   function Mentions (Text, Name : Str) return Boolean is
      KEY   : constant Str := "Secret=" & Name;
      First : Positive     := Text'First;
      Found : Natural;
      begin
         loop
            Found := Index (Text, KEY, First);
            exit when Found = 0;
            declare
               AFTER : constant Natural := Found + KEY'Length;
            begin
               if (Found = Text'First or else Text (Found - 1) = LF)
                  and then (AFTER > Text'Last or else Text (AFTER) in ',' | LF | CR | ' ')
               then
                  return True;
               end if;
            end;
            First := Found + 1;
         end loop;
         return False;
      end;

   function Users_Of (Name : Str) return Str is
      Result : Str_Unbound;
      begin
         for Unit of Names loop
            if Mentions (Read (To_Str (Unit)), Name) then
               if Length (Result) > 0 then Append (Result, ", "); end if;
               Append (Result, To_Str (Unit));
            end if;
         end loop;
         return To_Str (Result);
      end;

   function List return Secret_List is
      Call   : Command;
      Output : Buffer;
      Code   : Integer := 0;
      begin
         Add (Call, "podman");
         Add (Call, "secret");
         Add (Call, "ls");
         Add (Call, "--noheading");
         Add (Call, "--format");
         Add (Call, "{{.Name}}|{{.UpdatedAt}}");
         Run (Call, Output, Code);
         declare
            TEXT   : constant Str := (if Code = 0 then Content (Output) else "");
            Result : Secret_List (1..Count (TEXT, (1 => LF)) + 1);
            Total  : Natural  := 0;
            Cursor : Positive := TEXT'First;
            Held   : Secret;
            Place  : Natural;
         begin
            Free (Output);
            while Cursor <= TEXT'Last loop
               declare
                  LINE : constant Str     := Slice (TEXT, Next_Line (TEXT, Cursor));
                  BAR  : constant Natural := Index (LINE, "|");
               begin
                  if BAR > LINE'First then
                     Total          := Total + 1;
                     Result (Total) := (Name    => To_Str_Unbound (LINE (LINE'First..BAR - 1)),
                                        Updated => To_Str_Unbound (LINE (BAR + 1..LINE'Last)),
                                        Used_By => To_Str_Unbound (Users_Of (LINE (LINE'First..BAR - 1))));
                  end if;
               end;
            end loop;
            for I in 2..Total loop
               Held  := Result (I);
               Place := I - 1;
               while Place >= 1 and then Held.Name < Result (Place).Name loop
                  Result (Place + 1) := Result (Place);
                  Place              := Place - 1;
               end loop;
               Result (Place + 1) := Held;
            end loop;
            return Result (1..Total);
         end;
      end;

   function Exists (Name : Str) return Boolean is
      begin
         for Item of List loop
            if To_Str (Item.Name) = Name then return True; end if;
         end loop;
         return False;
      end;

   procedure Store (Name, Value : Str; Output : in out Buffer; Succeeded : in out Boolean) is
      Call : Command;
      Code : Integer := 0;
      begin
         Add (Call, "podman");
         Add (Call, "secret");
         Add (Call, "create");
         Add (Call, "--replace");
         Add (Call, "--");
         Add (Call, Name);
         Add (Call, "-");
         Run (Call, Output, Code, Input => Value);
         Succeeded := Code = 0;
      end;

   procedure Remove (Name : Str; Output : in out Buffer; Succeeded : in out Boolean) is
      Call : Command;
      Code : Integer := 0;
      begin
         Add (Call, "podman");
         Add (Call, "secret");
         Add (Call, "rm");
         Add (Call, "--");
         Add (Call, Name);
         Run (Call, Output, Code);
         Succeeded := Code = 0;
      end;

end;
