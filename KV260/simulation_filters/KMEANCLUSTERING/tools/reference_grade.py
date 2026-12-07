from pathlib import Path
import re,subprocess

def build_grade(build_dir):
    s=Path('rtl/shared/portrait_grade.vhd').read_text().split('constant y : integer := luma(c);')[1].split('begin',1)[1].split('    end;')[0]
    s=re.sub(r'if (.+?) then',r'if (\1){',s).replace('end if;','}').replace('else','} else {')
    s=re.sub(r'c\((\d)\)',r'c[\1]',s)
    src='''#include <array>
    #include <vector>
    #include <cstdio>
    #include <algorithm>
    using RGB=std::array<int,3>;
    using namespace std;
    int luma(RGB c){return (c[0]+2*c[1]+c[2])/4;}
    RGB tone(RGB c,int r,int g,int b){RGB offset{r,g,b};for(int j=0;j<3;j++)c[j]=clamp(c[j]/4+offset[j],0,255);return c;}
    RGB grade(RGB c,int detail_y){int y=luma(c);
    '''+s+''' }
    RGB smooth(RGB c,RGB last,bool border){int d=0;for(int j=0;j<3;j++)d=max(d,abs(c[j]-(last[j]+8)/16));
    int gain=border?16:d<12?1:d<24?2:d<40?4:d<64?8:16;
    for(int j=0;j<3;j++)last[j]=((16-gain)*last[j]+16*gain*c[j]+8)/16;return last;}
    RGB rounded(RGB q){for(int &v:q)v=(v+8)/16;return q;}
    int main(int argc,char** argv){int w=atoi(argv[1]);vector<RGB> rows(w);RGB left{};unsigned char in[3],out[3];
    for(int i=0;fread(in,1,3,stdin)==3;i++){RGB c{in[0],in[1],in[2]};int x=i%w, light=luma(c);
    left=smooth(c,left,x==0);rows[x]=smooth(rounded(left),rows[x],i<w);
    RGB g=grade(rounded(rows[x]),light);for(int j=0;j<3;j++)out[j]=g[j];fwrite(out,1,3,stdout);} }'''
    source=build_dir/'grade.cpp'
    binary=build_dir/'grade'
    source.write_text(src)
    subprocess.run(['g++','-std=c++17','-O2',str(source),'-o',str(binary)],check=True)
    return binary
