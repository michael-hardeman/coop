with Sparrow.Json; use Sparrow.Json;

package body Coop_Chat is

   -----------
   -- Turns --
   -----------

   procedure Drop_Oldest_Exchange (This : in out Conversation) is
      Cut : Natural := 0;
      begin
         for I in 2..This.Count loop
            if This.Turns (I).Kind = User_Text then
               Cut := I - 1;
               exit;
            end if;
         end loop;
         if Cut = 0 then Cut := This.Count; end if;
         for I in Cut + 1..This.Count loop
            This.Turns (I - Cut) := This.Turns (I);
         end loop;
         This.Count := This.Count - Cut;
      end;

   procedure Append (This : in out Conversation; Item : Turn) is
      begin
         if This.Count = MAX_TURNS then Drop_Oldest_Exchange (This); end if;
         This.Count              := This.Count + 1;
         This.Turns (This.Count) := Item;
      end;

   function Pending (This : Conversation) return Natural is
      begin
         for I in 1..This.Count loop
            if This.Turns (I).Kind = Tool_Call and then not This.Turns (I).Done then return I; end if;
         end loop;
         return 0;
      end;

   function Allows (This : Conversation; Tool_Name : Str) return Boolean
      is (Index (This.Allowed, "|" & Tool_Name & "|") > 0);

   procedure Allow (This : in out Conversation; Tool_Name : Str) is
      begin
         if not Allows (This, Tool_Name) then
            Append (This.Allowed, "|" & Tool_Name & "|");
         end if;
      end;

   ------------
   -- Events --
   ------------

   procedure Add (This : in out Event_List; Kind : Event_Kind; Text : Str; Detail : Str := "") is
      begin
         if This.Count = MAX_EVENTS then return; end if;
         This.Count              := This.Count + 1;
         This.Items (This.Count) := (Kind => Kind, Text => To_Str_Unbound (Text), Detail => To_Str_Unbound (Detail));
      end;

   function Kind_Name (Kind : Event_Kind) return Str_UTF8
      is (case Kind is
            when User_Event     => "user",
            when Say_Event      => "say",
            when Tool_Event     => "tool",
            when Ask_Event      => "ask",
            when Navigate_Event => "navigate",
            when Animate_Event  => "animate",
            when Error_Event    => "error");

   function To_Json (This : Event_List) return Str is
      Output : aliased Buffer;
      Writer : Builder (Output'Access);
      begin
         Begin_Object (Writer);
         Key (Writer, "events");
         Begin_Array (Writer);
         for I in 1..This.Count loop
            Begin_Object (Writer);
            Member (Writer, "type",   Kind_Name (This.Items (I).Kind));
            Member (Writer, "text",   Str_UTF8 (To_Str (This.Items (I).Text)));
            Member (Writer, "detail", Str_UTF8 (To_Str (This.Items (I).Detail)));
            End_Object (Writer);
         end loop;
         End_Array (Writer);
         End_Object (Writer);
         declare
            RESULT : constant Str := Content (Output);
         begin
            Free (Output);
            return RESULT;
         end;
      end;

end;
