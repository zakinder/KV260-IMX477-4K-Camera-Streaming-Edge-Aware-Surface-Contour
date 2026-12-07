use work.rgb_live_matte_pkg.all;
package portrait_grade is
    function grade_pixel(c : rgb8; detail_y : integer) return rgb8;
end package;
package body portrait_grade is
    function tone(c : rgb8; r,g,b : integer) return rgb8 is
    begin
        return (minimum(255,maximum(0,c(0)/4+r)), minimum(255,maximum(0,c(1)/4+g)), minimum(255,maximum(0,c(2)/4+b)));
    end;
    function grade_pixel(c : rgb8; detail_y : integer) return rgb8 is
        constant y : integer := luma(c);
    begin
        if c(0) <= 113 then
            if c(0) <= 57 then
                if c(0)-c(2) <= 12 then
                    if c(1)-c(2) <= 7 then
                        if c(1) <= 27 then
                            if c(0)-c(2) <= -1 then
                                return tone(c, 32, 37, 46);
                            else
                                return tone(c, 38, 38, 40);
                            end if;
                        else
                            if c(1)-c(2) <= 6 then
                                if c(0) <= 38 then
                                    if c(0)-c(2) <= -5 then
                                        return tone(c, 37, 48, 66);
                                    else
                                        return tone(c, 37, 37, 39);
                                    end if;
                                else
                                    if c(0)-c(2) <= 0 then
                                        return tone(c, 30, 39, 52);
                                    else
                                        if c(0)-c(1) <= 6 then
                                            if c(0)-c(1) <= 3 then
                                                if c(0)-c(1) <= 1 then
                                                    return tone(c, 35, 34, 37);
                                                else
                                                    return tone(c, 57, 55, 58);
                                                end if;
                                            else
                                                return tone(c, 34, 35, 38);
                                            end if;
                                        else
                                            return tone(c, 55, 51, 48);
                                        end if;
                                    end if;
                                end if;
                            else
                                if c(0) <= 44 then
                                    if detail_y-y <= -3 then
                                        return tone(c, 57, 54, 59);
                                    else
                                        return tone(c, 33, 33, 37);
                                    end if;
                                else
                                    return tone(c, 57, 55, 57);
                                end if;
                            end if;
                        end if;
                    else
                        if c(2) <= 37 then
                            if detail_y-y <= 9 then
                                if detail_y-y <= 4 then
                                    if detail_y-y <= -4 then
                                        return tone(c, 54, 53, 58);
                                    else
                                        return tone(c, 32, 32, 37);
                                    end if;
                                else
                                    return tone(c, 52, 51, 56);
                                end if;
                            else
                                return tone(c, 121, 120, 122);
                            end if;
                        else
                            if detail_y-y <= -13 then
                                return tone(c, 34, 34, 36);
                            else
                                return tone(c, 66, 66, 59);
                            end if;
                        end if;
                    end if;
                else
                    if c(0)-c(1) <= 3 then
                        return tone(c, 71, 72, 65);
                    else
                        if c(2) <= 29 then
                            if detail_y-y <= 6 then
                                return tone(c, 43, 39, 40);
                            else
                                return tone(c, 75, 62, 56);
                            end if;
                        else
                            if c(0)-c(1) <= 9 then
                                if c(2) <= 34 then
                                    return tone(c, 80, 68, 61);
                                else
                                    if c(0)-c(1) <= 5 then
                                        return tone(c, 76, 76, 70);
                                    else
                                        return tone(c, 32, 33, 36);
                                    end if;
                                end if;
                            else
                                if detail_y-y <= -14 then
                                    return tone(c, 41, 36, 38);
                                else
                                    return tone(c, 76, 64, 59);
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if c(0) <= 78 then
                    if detail_y-y <= -13 then
                        if c(1)-c(2) <= 12 then
                            if c(1) <= 63 then
                                if c(1)-c(2) <= 10 then
                                    if c(2) <= 46 then
                                        return tone(c, 63, 58, 54);
                                    else
                                        if c(1)-c(2) <= 7 then
                                            return tone(c, 52, 51, 57);
                                        else
                                            return tone(c, 32, 30, 33);
                                        end if;
                                    end if;
                                else
                                    return tone(c, 73, 69, 65);
                                end if;
                            else
                                if c(1)-c(2) <= 9 then
                                    return tone(c, 49, 49, 58);
                                else
                                    return tone(c, 29, 28, 30);
                                end if;
                            end if;
                        else
                            if c(1) <= 57 then
                                return tone(c, 71, 57, 54);
                            else
                                return tone(c, 72, 72, 67);
                            end if;
                        end if;
                    else
                        if c(2) <= 56 then
                            if c(1)-c(2) <= 10 then
                                if c(2) <= 41 then
                                    if c(0)-c(2) <= 19 then
                                        return tone(c, 53, 52, 57);
                                    else
                                        if y <= 44 then
                                            return tone(c, 76, 61, 54);
                                        else
                                            if c(0)-c(1) <= 34 then
                                                return tone(c, 82, 66, 60);
                                            else
                                                return tone(c, 120, 89, 78);
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if c(0)-c(1) <= 6 then
                                        if c(2) <= 46 then
                                            return tone(c, 76, 76, 69);
                                        else
                                            if c(0)-c(1) <= 3 then
                                                return tone(c, 40, 39, 43);
                                            else
                                                if detail_y-y <= 6 then
                                                    return tone(c, 53, 52, 56);
                                                else
                                                    return tone(c, 73, 75, 68);
                                                end if;
                                            end if;
                                        end if;
                                    else
                                        if c(0)-c(1) <= 14 then
                                            if c(1)-c(2) <= 9 then
                                                return tone(c, 49, 50, 54);
                                            else
                                                return tone(c, 56, 54, 56);
                                            end if;
                                        else
                                            return tone(c, 88, 78, 72);
                                        end if;
                                    end if;
                                end if;
                            else
                                if c(0)-c(2) <= 24 then
                                    if detail_y-y <= 28 then
                                        if c(2) <= 55 then
                                            if c(0)-c(1) <= 4 then
                                                return tone(c, 73, 72, 67);
                                            else
                                                return tone(c, 73, 73, 67);
                                            end if;
                                        else
                                            if c(0)-c(1) <= 5 then
                                                if c(0)-c(1) <= 4 then
                                                    return tone(c, 105, 106, 91);
                                                else
                                                    return tone(c, 134, 134, 134);
                                                end if;
                                            else
                                                return tone(c, 71, 72, 66);
                                            end if;
                                        end if;
                                    else
                                        return tone(c, 142, 140, 141);
                                    end if;
                                else
                                    if c(1)-c(2) <= 12 then
                                        return tone(c, 85, 73, 69);
                                    else
                                        if c(0)-c(1) <= 21 then
                                            if c(1)-c(2) <= 13 then
                                                return tone(c, 117, 92, 80);
                                            else
                                                return tone(c, 118, 93, 80);
                                            end if;
                                        else
                                            if c(1)-c(2) <= 14 then
                                                return tone(c, 75, 64, 60);
                                            else
                                                return tone(c, 116, 93, 80);
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        else
                            if c(0)-c(1) <= 3 then
                                if c(1) <= 72 then
                                    return tone(c, 43, 43, 47);
                                else
                                    return tone(c, 57, 57, 52);
                                end if;
                            else
                                if c(0)-c(2) <= 17 then
                                    return tone(c, 134, 132, 134);
                                else
                                    return tone(c, 104, 105, 92);
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if c(0)-c(1) <= 18 then
                        if c(2) <= 66 then
                            if c(0)-c(1) <= 6 then
                                if detail_y-y <= -16 then
                                    if c(1) <= 76 then
                                        return tone(c, 37, 37, 39);
                                    else
                                        return tone(c, 56, 56, 51);
                                    end if;
                                else
                                    if c(1)-c(2) <= 13 then
                                        return tone(c, 132, 131, 133);
                                    else
                                        if c(0) <= 82 then
                                            return tone(c, 104, 105, 91);
                                        else
                                            return tone(c, 103, 104, 91);
                                        end if;
                                    end if;
                                end if;
                            else
                                if c(1)-c(2) <= 18 then
                                    if c(2) <= 52 then
                                        if c(1)-c(2) <= 13 then
                                            return tone(c, 85, 75, 70);
                                        else
                                            return tone(c, 115, 91, 79);
                                        end if;
                                    else
                                        if c(1)-c(2) <= 15 then
                                            if c(0)-c(1) <= 11 then
                                                if detail_y-y <= -17 then
                                                    return tone(c, 48, 50, 54);
                                                else
                                                    return tone(c, 70, 71, 66);
                                                end if;
                                            else
                                                return tone(c, 50, 50, 55);
                                            end if;
                                        else
                                            if c(0)-c(2) <= 25 then
                                                return tone(c, 70, 71, 66);
                                            else
                                                return tone(c, 82, 84, 75);
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if c(1)-c(2) <= 20 then
                                        if c(2) <= 64 then
                                            return tone(c, 105, 107, 94);
                                        else
                                            return tone(c, 81, 83, 76);
                                        end if;
                                    else
                                        return tone(c, 104, 106, 94);
                                    end if;
                                end if;
                            end if;
                        else
                            if c(0)-c(1) <= 8 then
                                if c(0)-c(1) <= 2 then
                                    if c(1)-c(2) <= 19 then
                                        return tone(c, 38, 38, 43);
                                    else
                                        return tone(c, 58, 55, 54);
                                    end if;
                                else
                                    if detail_y-y <= -2 then
                                        if detail_y-y <= -24 then
                                            return tone(c, 55, 53, 50);
                                        else
                                            if c(1)-c(2) <= 22 then
                                                return tone(c, 127, 127, 130);
                                            else
                                                return tone(c, 168, 165, 156);
                                            end if;
                                        end if;
                                    else
                                        return tone(c, 104, 105, 92);
                                    end if;
                                end if;
                            else
                                if c(2) <= 78 then
                                    if c(0)-c(2) <= 31 then
                                        if c(1)-c(2) <= 15 then
                                            return tone(c, 136, 134, 130);
                                        else
                                            return tone(c, 102, 104, 91);
                                        end if;
                                    else
                                        return tone(c, 102, 103, 92);
                                    end if;
                                else
                                    if c(0)-c(1) <= 9 then
                                        return tone(c, 125, 125, 130);
                                    else
                                        return tone(c, 102, 103, 91);
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if c(1)-c(2) <= 17 then
                            if detail_y-y <= -8 then
                                if c(0)-c(1) <= 38 then
                                    if c(0)-c(1) <= 25 then
                                        if detail_y-y <= -16 then
                                            return tone(c, 74, 65, 59);
                                        else
                                            return tone(c, 112, 90, 77);
                                        end if;
                                    else
                                        return tone(c, 80, 59, 54);
                                    end if;
                                else
                                    return tone(c, 128, 95, 83);
                                end if;
                            else
                                if c(0)-c(1) <= 35 then
                                    if c(2) <= 42 then
                                        if c(0)-c(1) <= 24 then
                                            return tone(c, 118, 95, 81);
                                        else
                                            return tone(c, 83, 69, 61);
                                        end if;
                                    else
                                        if c(2) <= 56 then
                                            if c(0)-c(2) <= 43 then
                                                if c(1)-c(2) <= 16 then
                                                    return tone(c, 116, 92, 80);
                                                else
                                                    return tone(c, 118, 94, 80);
                                                end if;
                                            else
                                                if c(2) <= 48 then
                                                    return tone(c, 85, 72, 66);
                                                else
                                                    return tone(c, 131, 95, 86);
                                                end if;
                                            end if;
                                        else
                                            return tone(c, 72, 69, 67);
                                        end if;
                                    end if;
                                else
                                    return tone(c, 133, 99, 85);
                                end if;
                            end if;
                        else
                            if detail_y-y <= -16 then
                                if c(0)-c(1) <= 33 then
                                    if c(1)-c(2) <= 19 then
                                        return tone(c, 97, 85, 74);
                                    else
                                        return tone(c, 111, 89, 78);
                                    end if;
                                else
                                    return tone(c, 73, 52, 50);
                                end if;
                            else
                                if c(1) <= 64 then
                                    if c(0)-c(1) <= 28 then
                                        return tone(c, 117, 93, 80);
                                    else
                                        return tone(c, 112, 91, 79);
                                    end if;
                                else
                                    if c(0) <= 104 then
                                        if c(0)-c(1) <= 31 then
                                            if c(1) <= 74 then
                                                return tone(c, 116, 93, 80);
                                            else
                                                return tone(c, 111, 88, 78);
                                            end if;
                                        else
                                            return tone(c, 109, 90, 79);
                                        end if;
                                    else
                                        if detail_y-y <= 2 then
                                            return tone(c, 113, 91, 79);
                                        else
                                            if c(1) <= 81 then
                                                if c(2) <= 52 then
                                                    return tone(c, 125, 101, 85);
                                                else
                                                    return tone(c, 154, 120, 98);
                                                end if;
                                            else
                                                return tone(c, 111, 88, 79);
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        else
            if c(1) <= 154 then
                if c(0) <= 139 then
                    if c(0)-c(1) <= 24 then
                        if c(2) <= 89 then
                            if c(0)-c(2) <= 33 then
                                if detail_y-y <= -2 then
                                    return tone(c, 123, 124, 129);
                                else
                                    return tone(c, 101, 102, 90);
                                end if;
                            else
                                return tone(c, 99, 101, 90);
                            end if;
                        else
                            if detail_y-y <= -2 then
                                if detail_y-y <= -22 then
                                    return tone(c, 91, 93, 82);
                                else
                                    if c(0)-c(1) <= 7 then
                                        if c(0)-c(2) <= 25 then
                                            return tone(c, 159, 160, 157);
                                        else
                                            return tone(c, 190, 188, 186);
                                        end if;
                                    else
                                        if detail_y-y <= -11 then
                                            return tone(c, 94, 96, 85);
                                        else
                                            return tone(c, 120, 121, 126);
                                        end if;
                                    end if;
                                end if;
                            else
                                if c(0)-c(2) <= 26 then
                                    if c(1)-c(2) <= 14 then
                                        return tone(c, 100, 82, 77);
                                    else
                                        return tone(c, 23, 22, 26);
                                    end if;
                                else
                                    if c(2) <= 92 then
                                        return tone(c, 97, 99, 88);
                                    else
                                        if c(0)-c(1) <= 9 then
                                            return tone(c, 184, 182, 182);
                                        else
                                            return tone(c, 113, 114, 119);
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if detail_y-y <= -13 then
                            if c(1) <= 86 then
                                if detail_y-y <= -22 then
                                    return tone(c, 100, 80, 70);
                                else
                                    if c(0)-c(1) <= 38 then
                                        return tone(c, 152, 120, 98);
                                    else
                                        return tone(c, 110, 90, 78);
                                    end if;
                                end if;
                            else
                                return tone(c, 143, 118, 97);
                            end if;
                        else
                            if c(0)-c(1) <= 32 then
                                if c(1)-c(2) <= 26 then
                                    if c(2) <= 63 then
                                        return tone(c, 112, 90, 79);
                                    else
                                        return tone(c, 144, 120, 103);
                                    end if;
                                else
                                    return tone(c, 94, 95, 86);
                                end if;
                            else
                                if c(1) <= 80 then
                                    if detail_y-y <= 3 then
                                        return tone(c, 132, 96, 84);
                                    else
                                        if c(0)-c(1) <= 52 then
                                            return tone(c, 147, 115, 96);
                                        else
                                            if c(1)-c(2) <= 14 then
                                                return tone(c, 148, 107, 93);
                                            else
                                                return tone(c, 182, 152, 128);
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if detail_y-y <= -8 then
                                        return tone(c, 152, 119, 98);
                                    else
                                        if detail_y-y <= 18 then
                                            return tone(c, 154, 120, 99);
                                        else
                                            return tone(c, 156, 123, 104);
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    end if;
                else
                    if c(0)-c(1) <= 21 then
                        if detail_y-y <= -8 then
                            if detail_y-y <= -11 then
                                if c(1)-c(2) <= 31 then
                                    if c(2) <= 115 then
                                        return tone(c, 92, 94, 84);
                                    else
                                        return tone(c, 86, 87, 78);
                                    end if;
                                else
                                    return tone(c, 148, 149, 146);
                                end if;
                            else
                                if c(1)-c(2) <= 30 then
                                    return tone(c, 116, 116, 123);
                                else
                                    return tone(c, 150, 150, 153);
                                end if;
                            end if;
                        else
                            if c(0)-c(2) <= 30 then
                                return tone(c, 59, 46, 54);
                            else
                                if c(0)-c(1) <= 12 then
                                    if c(1)-c(2) <= 27 then
                                        return tone(c, 118, 119, 125);
                                    else
                                        if c(2) <= 105 then
                                            return tone(c, 156, 155, 158);
                                        else
                                            if c(0)-c(2) <= 38 then
                                                return tone(c, 185, 183, 183);
                                            else
                                                return tone(c, 116, 117, 124);
                                            end if;
                                        end if;
                                    end if;
                                else
                                    if detail_y-y <= -6 then
                                        if c(2) <= 110 then
                                            return tone(c, 155, 154, 158);
                                        else
                                            if c(0)-c(2) <= 43 then
                                                return tone(c, 114, 115, 122);
                                            else
                                                if c(2) <= 116 then
                                                    return tone(c, 153, 152, 157);
                                                else
                                                    return tone(c, 151, 150, 154);
                                                end if;
                                            end if;
                                        end if;
                                    else
                                        if detail_y-y <= 31 then
                                            return tone(c, 152, 152, 156);
                                        else
                                            return tone(c, 173, 175, 178);
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if c(0)-c(1) <= 50 then
                            if c(2) <= 80 then
                                if detail_y-y <= 13 then
                                    if c(0)-c(1) <= 47 then
                                        if c(1)-c(2) <= 30 then
                                            if c(1) <= 106 then
                                                return tone(c, 150, 118, 97);
                                            else
                                                return tone(c, 174, 142, 120);
                                            end if;
                                        else
                                            if c(0)-c(1) <= 40 then
                                                return tone(c, 101, 102, 93);
                                            else
                                                return tone(c, 152, 117, 97);
                                            end if;
                                        end if;
                                    else
                                        return tone(c, 150, 117, 98);
                                    end if;
                                else
                                    return tone(c, 173, 140, 119);
                                end if;
                            else
                                return tone(c, 173, 140, 120);
                            end if;
                        else
                            if c(1) <= 97 then
                                if detail_y-y <= -14 then
                                    return tone(c, 118, 90, 78);
                                else
                                    if c(1)-c(2) <= 21 then
                                        return tone(c, 149, 109, 95);
                                    else
                                        if c(0)-c(1) <= 62 then
                                            if c(2) <= 61 then
                                                return tone(c, 145, 115, 97);
                                            else
                                                return tone(c, 170, 141, 121);
                                            end if;
                                        else
                                            return tone(c, 175, 147, 126);
                                        end if;
                                    end if;
                                end if;
                            else
                                if c(2) <= 75 then
                                    if c(1)-c(2) <= 35 then
                                        if detail_y-y <= -17 then
                                            return tone(c, 154, 126, 112);
                                        else
                                            return tone(c, 177, 145, 126);
                                        end if;
                                    else
                                        if c(0)-c(1) <= 54 then
                                            if c(0) <= 159 then
                                                return tone(c, 150, 117, 98);
                                            else
                                                if c(1)-c(2) <= 36 then
                                                    return tone(c, 176, 144, 125);
                                                else
                                                    return tone(c, 148, 116, 97);
                                                end if;
                                            end if;
                                        else
                                            return tone(c, 176, 144, 125);
                                        end if;
                                    end if;
                                else
                                    return tone(c, 171, 140, 121);
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            else
                if c(1)-c(2) <= 39 then
                    if c(2) <= 164 then
                        if c(0)-c(2) <= 32 then
                            if c(1)-c(2) <= 31 then
                                return tone(c, 19, 17, 26);
                            else
                                return tone(c, 130, 128, 132);
                            end if;
                        else
                            if detail_y-y <= -13 then
                                if c(1)-c(2) <= 31 then
                                    return tone(c, 82, 85, 75);
                                else
                                    return tone(c, 145, 144, 148);
                                end if;
                            else
                                if detail_y-y <= 1 then
                                    if c(2) <= 140 then
                                        if detail_y-y <= -7 then
                                            return tone(c, 146, 146, 149);
                                        else
                                            return tone(c, 148, 148, 152);
                                        end if;
                                    else
                                        if c(1) <= 200 then
                                            return tone(c, 141, 141, 146);
                                        else
                                            return tone(c, 160, 160, 163);
                                        end if;
                                    end if;
                                else
                                    if c(1) <= 175 then
                                        if c(1)-c(2) <= 36 then
                                            if c(2) <= 141 then
                                                return tone(c, 148, 148, 153);
                                            else
                                                return tone(c, 172, 174, 175);
                                            end if;
                                        else
                                            if c(0) <= 171 then
                                                return tone(c, 181, 178, 180);
                                            else
                                                return tone(c, 178, 175, 177);
                                            end if;
                                        end if;
                                    else
                                        if c(0)-c(2) <= 36 then
                                            if y <= 168 then
                                                return tone(c, 178, 175, 179);
                                            else
                                                return tone(c, 173, 173, 175);
                                            end if;
                                        else
                                            if c(0)-c(2) <= 49 then
                                                return tone(c, 170, 170, 172);
                                            else
                                                return tone(c, 143, 143, 148);
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end if;
                        end if;
                    else
                        if c(0)-c(1) <= 16 then
                            if detail_y-y <= -8 then
                                return tone(c, 138, 138, 144);
                            else
                                if c(1)-c(2) <= 30 then
                                    return tone(c, 168, 168, 170);
                                else
                                    if c(1) <= 210 then
                                        if c(0)-c(1) <= 15 then
                                            return tone(c, 160, 160, 163);
                                        else
                                            if c(1)-c(2) <= 35 then
                                                if detail_y-y <= 8 then
                                                    return tone(c, 136, 136, 142);
                                                else
                                                    return tone(c, 160, 161, 164);
                                                end if;
                                            else
                                                return tone(c, 160, 161, 163);
                                            end if;
                                        end if;
                                    else
                                        return tone(c, 158, 159, 160);
                                    end if;
                                end if;
                            end if;
                        else
                            if c(1) <= 209 then
                                return tone(c, 137, 137, 142);
                            else
                                return tone(c, 157, 158, 161);
                            end if;
                        end if;
                    end if;
                else
                    if c(1) <= 177 then
                        return tone(c, 162, 133, 115);
                    else
                        if y <= 175 then
                            return tone(c, 178, 175, 177);
                        else
                            return tone(c, 176, 172, 176);
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end;
end package body;
